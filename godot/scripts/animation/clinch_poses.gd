class_name ClinchPoses
extends RefCounted
## The clinch in motion, for BOTH fighters: leaning on the fence, turning out, the fight for the grip and
## the strikes (docs/clinch_kaefig.md). The open clinch (GrapplePoses.hold) is one of three places a pair
## can be in; at the fence one presses and the other one has his back on it.
##
## A hand holds a PART of the partner's body and not a point in the room: its goal follows the body he was
## drawn with last (CombatAnimState.opp_body), so the grips stay on him while both bodies move. Without
## one (previews, tests) the goals of the keys are used, which are written for two still fighters.
##
## What a fighter does comes from the simulation (who is at the fence, the running turn, the swing); this
## class only keeps the weights that ease in and out. Pictures: tools/qa/qa_closeup.gd --case=cage_...

## Where the pair stands: away from the fence, the one who presses, the one with his back on it.
enum { OPEN, PRESS, PIN }
## (The strikes of the one whose legs are held: a place of their own.)
const CAUGHT_PLACE := 3
## Parts of the partner's body a hand can hold.
enum { NECK, CHEST, PELVIS, ARM_L, ARM_R, THIGH_L, THIGH_R }

const ROLES: Array[StringName] = [&"control", &"held"]
const ARM := [FighterPose.HAND_L, FighterPose.ELBOW_L, FighterPose.WRIST_L, FighterPose.CLAV_L]

## Body at the fence (channel -> value), the same for both grips.
const BODY := {
	PRESS: {
		FighterPose.HIP_POS: Vector3(0.02, 0.825, 0.275), FighterPose.HIP_ROT: Vector3(0.38, -0.10, 0.0),
		FighterPose.SPINE_ROT: Vector3(0.30, 0.08, -0.24), FighterPose.NECK_ROT: Vector3(0.10, 0.10, -0.1),
		FighterPose.FOOT_L: Vector3(0.0, 0.0865, 0.42), FighterPose.FOOT_R: Vector3(-0.20, 0.135, -0.25),
		FighterPose.FOOT_L_ROT: Vector3(0.0, 0.1, 0.0), FighterPose.FOOT_R_ROT: Vector3(0.45, -0.35, 0.0),
		FighterPose.KNEE_L: Vector3(-0.35, 0.0, 1.0), FighterPose.KNEE_R: Vector3(-0.2, 0.0, 1.0),
		FighterPose.TOES: Vector3(0.0, -0.45, 0.0),
	},
	PIN: {
		FighterPose.HIP_POS: Vector3(0.0, 0.87, -0.215), FighterPose.HIP_ROT: Vector3(-0.04, -0.06, 0.0),
		FighterPose.SPINE_ROT: Vector3(0.06, 0.06, -0.16), FighterPose.NECK_ROT: Vector3(0.12, 0.25, -0.1),
		FighterPose.FOOT_L: Vector3(0.23, 0.0865, 0.05), FighterPose.FOOT_R: Vector3(-0.27, 0.0865, -0.04),
		FighterPose.FOOT_L_ROT: Vector3(0.0, 0.25, 0.0), FighterPose.FOOT_R_ROT: Vector3(0.0, -0.4, 0.0),
		FighterPose.KNEE_L: Vector3(0.35, 0.0, 1.0), FighterPose.KNEE_R: Vector3(-0.7, 0.0, 1.0),
		FighterPose.TOES: Vector3.ZERO,
	},
}
## Grips at the fence for the left and the right hand: [part, glove in the frame of the part (m), elbow
## direction, wrist]. The better grip of the one who presses: both arms under his; on the fence: one hand
## on the neck, the other arm under his. The weaker one: arm and hip / both arms over his.
const GRIPS := {
	PRESS: {
		&"control": [
			[CHEST, Vector3(-0.265, -0.10, -0.03), Vector3(0.8, -0.6, 0.0), Vector3.ZERO],
			[CHEST, Vector3(0.262, -0.10, -0.03), Vector3(-0.8, -0.6, 0.0), Vector3.ZERO]],
		&"held": [
			[ARM_R, Vector3(-0.02, 0.125, -0.02), Vector3(1.0, 0.0, -0.2), Vector3(-0.4, 0.0, 0.0)],
			[PELVIS, Vector3(0.22, 0.11, 0.03), Vector3(-0.8, -0.6, 0.0), Vector3.ZERO]],
	},
	PIN: {
		&"control": [
			[NECK, Vector3(-0.02, 0.0, -0.115), Vector3(0.8, 0.2, 0.4), Vector3(-0.5, -0.3, 0.0)],
			[CHEST, Vector3(0.225, -0.06, -0.06), Vector3(-0.9, -0.5, 0.0), Vector3.ZERO]],
		&"held": [
			[CHEST, Vector3(-0.12, 0.05, -0.17), Vector3(1.0, 0.1, 0.0), Vector3(-0.3, 0.0, 0.0)],
			[CHEST, Vector3(0.12, 0.05, -0.17), Vector3(-1.0, 0.1, 0.0), Vector3(0.3, 0.0, 0.0)]],
	},
}
## The leg attack at the fence, when the legs go to the attacker's left (mirrored for the other side): SHOT
## he who does it, on one knee with the head beside the hip and both thighs in his arms; CAUGHT the one on
## the fence, bent over him, one hand on his neck, the other on his back.
enum { SHOT, CAUGHT }
const LEGS_BODY := {
	SHOT: {
		FighterPose.HIP_POS: Vector3(0.09, 0.48, 0.13), FighterPose.HIP_ROT: Vector3(0.75, 0.0, 0.0),
		FighterPose.SPINE_ROT: Vector3(0.15, 0.0, -0.22), FighterPose.NECK_ROT: Vector3(-0.40, 0.10, -0.10),
		FighterPose.FOOT_L: Vector3(0.33, 0.0865, 0.42), FighterPose.FOOT_L_ROT: Vector3(0.0, 0.2, 0.0),
		FighterPose.KNEE_L: Vector3(0.4, 0.1, 1.0), FighterPose.FOOT_R_ROT: Vector3(1.05, -0.2, 0.0),
		FighterPose.TOES: Vector3(0.0, -0.7, 0.0), FighterPose.MISC: Vector3(0.3, 0.0, 0.0),
	},
	CAUGHT: {
		FighterPose.HIP_POS: Vector3(0.0, 0.80, -0.20), FighterPose.HIP_ROT: Vector3(0.38, 0.0, 0.0),
		FighterPose.SPINE_ROT: Vector3(0.38, 0.0, 0.08), FighterPose.NECK_ROT: Vector3(0.15, 0.0, 0.0),
		FighterPose.FOOT_L: Vector3(0.21, 0.0865, 0.10), FighterPose.FOOT_R: Vector3(-0.22, 0.0865, 0.04),
		FighterPose.FOOT_L_ROT: Vector3(0.0, 0.25, 0.0), FighterPose.FOOT_R_ROT: Vector3(0.0, -0.35, 0.0),
		FighterPose.KNEE_L: Vector3(0.0, 0.0, 1.0), FighterPose.KNEE_R: Vector3(-0.05, 0.0, 1.0),
		FighterPose.TOES: Vector3.ZERO, FighterPose.MISC: Vector3(0.3, 0.0, 0.0),
	},
}
const LEGS_GRIPS := {
	SHOT: [
		[THIGH_R, Vector3(-0.04, -0.08, -0.135), Vector3(0.85, 0.10, 0.35), Vector3(0.0, 0.25, 0.0)],
		[THIGH_L, Vector3(0.08, -0.02, -0.135), Vector3(-0.90, 0.10, -0.35), Vector3(0.0, 0.25, 0.0)]],
	CAUGHT: [
		[CHEST, Vector3(-0.08, -0.08, -0.17), Vector3(0.84, -0.40, 0.20), Vector3(-0.3, 0.0, 0.0)],
		[NECK, Vector3(0.0, 0.0, -0.115), Vector3(-0.92, -0.35, 0.0), Vector3(0.3, 0.0, 0.0)]],
}
## Share of the attack in which both get down there; from LEGS_LIFT on (nobody stopped him) the feet leave
## the mat.
const LEGS_DOWN := 0.36
const LEGS_LIFT := GrappleData.DENY_UNTIL
## Way of the front foot round his leg: how far it swings out and back (m).
const ROUND_HIS_LEG := Vector3(0.12, 0.0, -0.28)
## The fall after it: the attacker comes up with the thighs in his arms (SHOT), the other one slides down
## the fence with his legs in the air (CAUGHT). From there on as after every takedown (GrapplePoses).
const FALL_UP := {
	SHOT: {
		FighterPose.HIP_POS: Vector3(0.06, 0.62, -0.06), FighterPose.HIP_ROT: Vector3(0.78, 0.30, 0.0),
		FighterPose.SPINE_ROT: Vector3(0.12, 0.10, -0.12), FighterPose.NECK_ROT: Vector3(-0.40, 0.20, 0.0),
		FighterPose.FOOT_L: Vector3(0.20, 0.0865, 0.22), FighterPose.FOOT_R: Vector3(-0.22, 0.11, -0.28),
		FighterPose.FOOT_L_ROT: Vector3(0.0, 0.3, 0.0), FighterPose.FOOT_R_ROT: Vector3(0.35, -0.1, 0.0),
		FighterPose.KNEE_L: Vector3(0.3, 0.0, 1.0), FighterPose.KNEE_R: Vector3(-0.2, 0.0, 1.0),
		FighterPose.TOES: Vector3(0.0, -0.4, 0.0), FighterPose.MISC: Vector3(0.3, 0.0, 0.0),
	},
	CAUGHT: {
		FighterPose.HIP_POS: Vector3(0.0, 0.56, 0.0), FighterPose.HIP_ROT: Vector3(0.10, 0.0, 0.0),
		FighterPose.SPINE_ROT: Vector3(0.50, 0.0, 0.0), FighterPose.NECK_ROT: Vector3(0.45, 0.0, 0.0),
		FighterPose.FOOT_L: Vector3(0.37, 0.50, 0.57), FighterPose.FOOT_R: Vector3(-0.37, 0.48, 0.55),
		FighterPose.KNEE_L: Vector3(1.1, 1.0, 0.3), FighterPose.KNEE_R: Vector3(-1.1, 1.0, 0.3),
		FighterPose.TOES: Vector3.ZERO, FighterPose.MISC: Vector3(0.4, 1.0, 1.0),
	},
}
const FALL_TILT := -0.45
## The arms let go of the thighs / of his back in this share of the fall.
const FALL_HOLD := Vector2(0.5, 0.8)
const FALL_CLING := Vector2(0.30, 0.70)
## Steps of the attacker's feet (beside him, behind): share of the fall in which each one is on its way. The
## knee behind comes up first, the other foot steps in between once his legs are in the air.
const FALL_STEPS: Array[Vector2] = [Vector2(0.50, 0.85), Vector2(0.10, 0.45)]
## The open grips (GrapplePoses._build_clinch) hold these parts.
const OPEN_PART := { &"control": NECK, &"held": CHEST }

## How near (m) his back is to the fence and how squarely it faces it (cosine) when he starts to lean on it
## and when he does so fully.
const LEAN_FROM := 0.64
const LEAN_FULL := 0.38
const LEAN_ALIGN := Vector2(0.5, 0.9)
## The lean comes and goes at most this fast (1/s). A pair that does not push stands this much looser.
const LEAN_RATE := 3.2
const LOOSE := Vector2(0.74, 0.86)
## A foot on its way to its place at the fence is lifted this high (m).
const STEP_UP := 0.07
## A stopped turn: back into the hold (1/s).
const BACK_RATE := 2.8
## The body keeps this far (m) off the fence.
const FENCE_SKIN := 0.008
## A glove reaches this far (m) from the point the hand goes to.
const GLOVE_DEEP := 0.06
const FOOT_DEEP := 0.055
## Trunk and head for _off_wall: point -> thickness (m).
const FALL_SKIN := {
	HurtProxy.P_HEAD_A: 0.10, HurtProxy.P_HEAD_B: 0.10, HurtProxy.P_CHEST_L: 0.11, HurtProxy.P_CHEST_R: 0.11,
	HurtProxy.P_ABD_A: 0.11, HurtProxy.P_HIP_L: 0.11, HurtProxy.P_HIP_R: 0.11,
}
## His back hits the fence: length (s).
const BUMP_TIME := 0.45
## A holding arm is stretched to at most this share of its length.
const MAX_REACH := 0.94
## The most folded elbow (rad between upper arm and forearm), and the axis _bend measures from (chest frame).
const FOLD_MIN := 0.72
## The forearm of the elbow strike (_bend): drawn back, across his face at the contact, and with the fence
## behind, where it stays outside his head while the elbow comes down.
const ELBOW_BACK := Vector2(0.84, -0.1)
const ELBOW_HIT := Vector2(0.75, 0.8)
const ELBOW_DOWN := Vector2(0.8, -1.4)
## The shoulder keeps at least this far (m) from the head it strikes with the elbow.
const ELBOW_ROOM := 0.29
const ELBOW_NEAR := Vector3(-0.9, 0.1, 0.4)
const BEND_AXIS := Vector3(0.5145, 0.8575, 0.0)
## The same for the elbow down at the head at his hip: there the upper arm would point along that axis. (Turn
## of the forearm: 0 = down or inwards, PI / 2 = forwards.)
const LOW_AXIS := Vector3(0.0, 0.0, 1.0)
const LOW_BACK := Vector2(0.84, 1.4)
const LOW_HIT := Vector2(0.8, 1.1)
## The short punch from there: upper arm (chest) and elbow drawn back, and where the glove meets the head, seen
## from its middle, with the elbow to that side.
const PUNCH_BACK := Vector3(-0.75, 0.55, 0.35)
const PUNCH_FOLD := Vector2(0.80, 0.8)
const PUNCH_SIDE := Vector3(-0.9, 0.3, 0.4)
const PUNCH_ELBOW := Vector3(-0.9, 0.0, 0.5)


class Hold:
	extends RefCounted
	var key := GrapplePoses.GKey.new()
	var part := PackedInt32Array([CHEST, CHEST])
	## Each glove in the frame of the part it holds (partner's scale).
	var at := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
	## Where the partner's head and belly are in the key (own frame), and strike -> [wind-up, impact].
	var head := Vector3.ZERO
	var belly := Vector3.ZERO
	var strikes := {}


## place -> role -> Hold
var holds: Array[Dictionary] = [{}, {}, {}]
## SHOT / CAUGHT -> side of the legs (1, -1) -> Hold
var leg_holds: Array[Dictionary] = [{}, {}]
## SHOT / CAUGHT -> side -> key of the fall.
var falls: Array[Dictionary] = [{}, {}]
## Where the attacker's feet stand when it begins (world, model units), and how far the last fall was.
var _stood := PackedVector3Array([Vector3.ZERO, Vector3.ZERO])
var _fell := INF
var _gp: GrapplePoses
var _rig: FighterRig

## How firmly his back lies on the fence (0..1): BodyCollision does not push him through it.
var back := 0.0

# Eased state.
var _t := -INF
var _role := &""
## At the fence: + presses, - his back is on it.
var _cage := 0.0
var _push := 0.0
var _opp_push := 0.0
var _deny := 0.0
var _life := 0.0
## The turn: his own or the partner's, off the fence or for the grip, direction (+1 left), progress,
## weight of the set-up, of the swing, and how far each arm is on its way into the other grip.
var _turning := false
var _mine := false
var _off_fence := false
var _swap := false
var _dir := 1.0
var _u := 0.0
var _set := 0.0
var _way := 0.0
var _whirl := 0.0
var _q := PackedFloat32Array([0.0, 0.0])
var _bump := INF
var _bump_w := 0.0

## The leg attack: how far both are down (0..1, linear), who does it, side (+1 his left), progress; and
## whether the running strike goes down at him (the side, 0: no).
var _legs := 0.0
var _legs_mine := false
var _legs_dir := 1
var _legs_u := 0.0
var _low := 0

## The head the running elbow strike aims at, held from the contact on.
var _aim := Vector3.ZERO
var _aim_ok := false

# This frame.
var _live := false
var _x := Transform3D.IDENTITY
var _frames: Array[Transform3D] = []
var _known := PackedByteArray()
var _opp := PackedVector3Array()
## The fence in this fighter's frame: direction and distance (ZERO: too far away).
var _wall := Vector3.ZERO
var _wall_at := 0.0
## The hold as drawn last (without strikes): the start of a takedown.
var _last := FighterPose.new()
var _last_ok := false
var _k := FighterPose.new()
var _body := FighterPose.new()


# --- Keys -------------------------------------------------------------------------

## After every hold and strike of `gp` is final.
func build(gp: GrapplePoses) -> void:
	_gp = gp
	_rig = gp.rig
	_last_ok = false
	_t = -INF
	_frames.resize(7)
	_known.resize(7)
	for role in ROLES:
		var o := Hold.new()
		o.key = gp.hold[&"clinch"][role]
		holds[OPEN][role] = o
		for side: int in [PRESS, PIN]:
			var h := Hold.new()
			var p := gp._begin(h.key, o.key.pose, Basis.IDENTITY, 1.0)
			for ch: int in BODY[side]:
				p.v[ch] = BODY[side][ch]
			for s in 2:
				var g: Array = GRIPS[side][role][s]
				h.part[s] = g[0]
				h.at[s] = g[1]
				p.v[FighterPose.ELBOW_L + s] = g[2]
				p.v[FighterPose.WRIST_L + s] = g[3]
				p.v[FighterPose.CLAV_L + s] = Vector3(0.2, 0.05, 0.0)
			holds[side][role] = h
	var pts := PackedVector3Array()
	var there := GrapplePoses.xf_facing(GrapplePoses.LAYOUT[&"clinch"].x)
	for side: int in [OPEN, PRESS, PIN]:
		for role in ROLES:
			var h: Hold = holds[side][role]
			var other: Hold = holds[[OPEN, PIN, PRESS][side]][&"held" if role == &"control" else &"control"]
			_rig.apply(other.key.pose)
			_rig.body_points(pts)
			h.head = there * ((pts[HurtProxy.P_HEAD_A] + pts[HurtProxy.P_HEAD_B]) * 0.5)
			h.belly = there * ((pts[HurtProxy.P_ABD_A] + pts[HurtProxy.P_ABD_B]) * 0.5)
			for s in 2:
				var ch := FighterPose.HAND_L + s
				if side == OPEN:
					h.part[s] = OPEN_PART[role]
					h.at[s] = part_frame(h.part[s], pts).affine_inverse() * (there.affine_inverse() * (h.key.pose.v[ch] as Vector3))
				else:
					h.key.pose.v[ch] = there * (part_frame(h.part[s], pts) * h.at[s])
	for side: int in [OPEN, PRESS, PIN]:
		for role in ROLES:
			_build_strikes(holds[side][role], side, role)
	for d: int in [1, -1]:
		_build_legs(d, there)


## Both holds of the leg attack and the keys of the fall, the legs going to the attacker's left (`d` 1) or
## right (-1: the same with left and right changed over).
func _build_legs(d: int, there: Transform3D) -> void:
	for who: int in [SHOT, CAUGHT]:
		var h := Hold.new()
		var p := _gp._begin(h.key, holds[OPEN][&"held"].key.pose, Basis.IDENTITY, 0.0)
		for ch: int in LEGS_BODY[who]:
			p.v[ch] = LEGS_BODY[who][ch]
		for s in 2:
			var g: Array = LEGS_GRIPS[who][s]
			h.part[s] = g[0]
			h.at[s] = g[1]
			p.v[FighterPose.ELBOW_L + s] = g[2]
			p.v[FighterPose.WRIST_L + s] = g[3]
			p.v[FighterPose.CLAV_L + s] = Vector3(0.35, 0.0, 0.0) if who == SHOT else Vector3(0.2, 0.0, 0.0)
		if who == SHOT:
			_gp._knee_down(p, 1, Vector3(-0.1, 0.0, 1.0), Vector3(-0.1, 0.0, -1.0))
			p.v[FighterPose.MISC] = LEGS_BODY[SHOT][FighterPose.MISC]
		var k := GrapplePoses.GKey.new()
		var tilt := Basis(Vector3.RIGHT, FALL_TILT) if who == CAUGHT else Basis.IDENTITY
		var q := _gp._begin(k, p, tilt, 0.0)
		for ch: int in FALL_UP[who]:
			q.v[ch] = FALL_UP[who][ch]
		if who == CAUGHT:
			for ch: int in [FighterPose.HIP_POS, FighterPose.FOOT_L, FighterPose.FOOT_R, FighterPose.KNEE_L, FighterPose.KNEE_R]:
				q.v[ch] = tilt.inverse() * q.v[ch]
			# One hand looks for the mat behind him.
			_gp._arm(q, 0, Vector3(0.40, 0.42, -0.30), Vector3(0.7, -0.5, 0.2))
			_gp._arm(q, 1, Vector3(-0.10, 0.92, 0.42), Vector3(-0.9, -0.2, 0.0))
		if d < 0:
			_mirror(p)
			_mirror(q)
			h.part = PackedInt32Array([_other_side(h.part[1]), _other_side(h.part[0])])
			h.at = PackedVector3Array([h.at[1] * Vector3(-1.0, 1.0, 1.0), h.at[0] * Vector3(-1.0, 1.0, 1.0)])
		leg_holds[who][d] = h
		falls[who][d] = k
	var pts := PackedVector3Array()
	for who: int in [SHOT, CAUGHT]:
		var h: Hold = leg_holds[who][d]
		_rig.apply(leg_holds[1 - who][d].key.pose)
		_rig.body_points(pts)
		h.head = there * ((pts[HurtProxy.P_HEAD_A] + pts[HurtProxy.P_HEAD_B]) * 0.5)
		h.belly = there * ((pts[HurtProxy.P_ABD_A] + pts[HurtProxy.P_ABD_B]) * 0.5)
		for s in 2:
			h.key.pose.v[FighterPose.HAND_L + s] = there * (part_frame(h.part[s], pts) * h.at[s])
	if d > 0:
		_build_strikes(leg_holds[CAUGHT][d], CAUGHT_PLACE, &"held")


static func _other_side(part: int) -> int:
	match part:
		ARM_L: return ARM_R
		ARM_R: return ARM_L
		THIGH_L: return THIGH_R
		THIGH_R: return THIGH_L
	return part


## Frame of a part of a body from its points (FighterRig.body_points): x = its left, y = up, z = front.
static func part_frame(part: int, b: PackedVector3Array) -> Transform3D:
	var o := (b[HurtProxy.P_CHEST_L] + b[HurtProxy.P_CHEST_R]) * 0.5
	var x := (b[HurtProxy.P_CHEST_L] - b[HurtProxy.P_CHEST_R]).normalized()
	var up := b[HurtProxy.P_NECK_A] - b[HurtProxy.P_ABD_B]
	match part:
		NECK:
			o = (b[HurtProxy.P_NECK_A] + b[HurtProxy.P_NECK_B]) * 0.5
		PELVIS:
			o = (b[HurtProxy.P_HIP_L] + b[HurtProxy.P_HIP_R]) * 0.5
			x = (b[HurtProxy.P_HIP_L] - b[HurtProxy.P_HIP_R]).normalized()
			up = b[HurtProxy.P_ABD_B] - o
		ARM_L:
			o = b[HurtProxy.P_SH_L].lerp(b[HurtProxy.P_EL_L], 0.55)
		ARM_R:
			o = b[HurtProxy.P_SH_R].lerp(b[HurtProxy.P_EL_R], 0.55)
		THIGH_L, THIGH_R:
			var hip := HurtProxy.P_HIP_L if part == THIGH_L else HurtProxy.P_HIP_R
			o = b[hip].lerp(b[hip + 1], 0.55)
			x = (b[HurtProxy.P_HIP_L] - b[HurtProxy.P_HIP_R]).normalized()
			up = (b[hip] - b[hip + 1]).normalized()
			# (The leg can point sideways: its own axis counts, not the line through the hips.)
			x = (x - up * x.dot(up)).normalized()
	up = (up - x * x.dot(up)).normalized()
	return Transform3D(Basis(x, up, x.cross(up)), o)


## The strikes of a hold. The body channels count as a change of the hold, the striking arm as goals.
func _build_strikes(h: Hold, side: int, role: StringName) -> void:
	var R := GrapplePoses.R_HEAD
	var pinned := side == PIN or side == CAUGHT_PLACE
	if side == OPEN:
		h.strikes = _gp.strikes[&"clinch"][role]
	else:
		h.strikes = {}
		# Knee: the hips go back a little for it and come through, the thigh rises into his belly.
		var w := GrapplePoses.GKey.new()
		var p := _gp._begin(w, h.key.pose, Basis.IDENTITY, 1.0)
		p.v[FighterPose.HIP_ROT] += Vector3(-0.06, -0.14, 0.0)
		p.v[FighterPose.HIP_POS] += Vector3(0.05, 0.02, -0.09 if side == PRESS else 0.03)
		_gp._leg(p, 1, p.v[FighterPose.FOOT_R] + Vector3(0.0, 0.16, 0.0 if side == PRESS else 0.05), Vector3(-0.2, -0.1, 1.0), 1.0)
		var i := GrapplePoses.GKey.new()
		p = _gp._begin(i, h.key.pose, Basis.IDENTITY, 1.0)
		p.v[FighterPose.HIP_ROT] += Vector3(-0.30 if side == PRESS else -0.12, 0.0, 0.0)
		p.v[FighterPose.SPINE_ROT] += Vector3(0.22 if side == PRESS else 0.12, 0.0, 0.0)
		p.v[FighterPose.HIP_POS] += Vector3(0.05, 0.07, -0.06 if side == PRESS else 0.06)
		var hip := _gp._hip_w(p, 1)
		_gp._leg(p, 1, hip + Vector3(0.03, -0.36, 0.20), Vector3(0.0, 0.6, 1.0), 1.0)
		p.v[FighterPose.TOES] = Vector3(-0.3, 0.0, 0.0)
		h.strikes[&"knee"] = [w, i]
		# Short punch: off the grip, out and round into the side of his head.
		w = GrapplePoses.GKey.new()
		p = _gp._begin(w, h.key.pose, Basis.IDENTITY, 1.0)
		# (With the fence behind him the elbow goes down beside the ribs instead of back.)
		p.v[FighterPose.SPINE_ROT] += Vector3(0.0, -0.16 if side == PRESS else 0.0, 0.0)
		p.v[FighterPose.WRIST_R] = Vector3(0.6, 0.0, 0.0)
		if side == PRESS:
			_gp._arm(p, 1, _gp._shoulder_w(p, 1) + Vector3(-0.24, -0.02, 0.16), Vector3(-0.9, -0.4, -0.4))
		elif side == CAUGHT_PLACE:
			_punch_arm(p, h.head, 0.0, p.v)
		else:
			_gp._arm(p, 1, _gp._shoulder_w(p, 1) + Vector3(-0.24, 0.02, 0.22), Vector3(-0.8, -0.7, 0.3))
		i = GrapplePoses.GKey.new()
		p = _gp._begin(i, h.key.pose, Basis.IDENTITY, 1.0)
		p.v[FighterPose.HIP_ROT] += Vector3(0.0, 0.10, 0.0)
		p.v[FighterPose.SPINE_ROT] += Vector3(0.0, 0.18, 0.0)
		p.v[FighterPose.WRIST_R] = Vector3(1.0, 0.0, 0.0)
		if side == CAUGHT_PLACE:
			# Down on the head at his hip.
			_punch_arm(p, h.head, 1.0, p.v)
		else:
			_gp._arm(p, 1, h.head + (Vector3(-0.95, -0.15, -0.3) if side == PRESS else Vector3(-0.95, 0.0, 0.35)).normalized() * (R + GrapplePoses.FIST_R + 0.02), Vector3(-1.0, -0.4, -0.2) if side == PRESS else Vector3(-0.9, -0.6, 0.2))
		h.strikes[&"short_punch"] = [w, i]
	# Elbow: the arm comes up folded, shoulder back, then the tip slices round into the side of his head.
	var ew := GrapplePoses.GKey.new()
	var q := _gp._begin(ew, h.key.pose, Basis.IDENTITY, 1.0)
	if not pinned:
		q.v[FighterPose.HIP_ROT] += Vector3(0.0, -0.10, 0.0)
		q.v[FighterPose.SPINE_ROT] += Vector3(-0.05, -0.28, 0.06)
	q.v[FighterPose.CLAV_R] = Vector3(0.1, 0.12, 0.0)
	q.v[FighterPose.WRIST_R] = Vector3(0.0, 0.3, 0.0)
	_elbow_arm(q, h.head, side, 0.0, q.v)
	var ei := GrapplePoses.GKey.new()
	q = _gp._begin(ei, h.key.pose, Basis.IDENTITY, 1.0)
	q.v[FighterPose.HIP_ROT] += Vector3(0.0, 0.12, 0.0)
	q.v[FighterPose.SPINE_ROT] += Vector3(0.0, 0.10, 0.0)
	q.v[FighterPose.CLAV_R] = Vector3(0.2, 0.15, 0.0)
	q.v[FighterPose.WRIST_R] = Vector3(0.0, 0.3, 0.0)
	_elbow_room(q, h.head, pinned)
	_elbow_arm(q, h.head, side, 1.0, q.v)
	h.strikes[&"c_elbow"] = [ew, ei]


## The right arm of the elbow strike for the trunk of `p`, into `to` (the channels of a pose): `e` 0 = drawn
## back beside the shoulder, 1 = the tip on the head at `head`. The upper arm swings round the shoulder and
## the forearm stays folded, the fist in front of the own chest. `w` < 1: on the way from (back to) the arm
## that is in `to` already, turned at the shoulder and the elbow. With the fence behind him there
## is no room to draw back: the elbow comes down from above. `place`: as for _build_strikes.
func _elbow_arm(p: FighterPose, head: Vector3, place: int, e: float, to: PackedVector3Array, w := 1.0) -> void:
	var pinned := place == PIN or place == CAUGHT_PLACE
	var axis := LOW_AXIS if place == CAUGHT_PLACE else BEND_AXIS
	var l1: float = _rig.arm_l1[1]
	var r := GrapplePoses.R_HEAD + GrapplePoses.R_FORE - 0.01
	var sh := _rig.fk_shoulder(p, 1)
	var chest := _rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT]).basis
	var way := head - sh
	# (Rocked, he can hang with his head on this shoulder: near its joint the direction to it turns too fast.)
	way += chest * ELBOW_NEAR * maxf(0.2 - way.length(), 0.0)
	var d := maxf(way.length(), 0.01)
	var u := way / d
	var a := clampf((l1 * l1 - r * r + d * d) / (2.0 * d), -l1, l1)
	var side := Vector3(-0.8, 0.6, 0.0) if pinned else Vector3(-1.0, 0.25, 0.0)
	side = (side - u * side.dot(u)).normalized()
	var hit := (u * a + side * sqrt(maxf(l1 * l1 - a * a, 0.0))).normalized()
	hit = hit * chest
	var back := (Vector3(-0.80, 0.50, 0.33) if pinned else Vector3(-0.90, 0.05, -0.35)).normalized()
	var upper := back.slerp(hit, e)
	var bend := ELBOW_BACK.lerp(ELBOW_DOWN if pinned else ELBOW_HIT, e)
	if place == CAUGHT_PLACE:
		bend = LOW_BACK.lerp(LOW_HIT, e)
	_swing_arm(p, upper, bend, axis, to, w)


## The right arm of the short punch down on the head at `head` (his legs are held), as for _elbow_arm: `e` 0 =
## drawn back, 1 = the glove on the head.
func _punch_arm(p: FighterPose, head: Vector3, e: float, to: PackedVector3Array, w := 1.0) -> void:
	var sh := _rig.fk_shoulder(p, 1)
	var out := head + PUNCH_SIDE.normalized() * (GrapplePoses.R_HEAD + GrapplePoses.FIST_R)
	var hit := _arm_angles(p, out - sh, PUNCH_ELBOW)
	var bend := Vector2(hit[1].x, hit[1].y)
	_swing_arm(p, PUNCH_BACK.normalized().slerp(hit[0], e), PUNCH_FOLD.lerp(bend, e), LOW_AXIS, to, w)


## The right arm that reaches from the shoulder by `way`, elbow towards `pole`: direction of the upper arm for the
## chest of `p`, and its _bend about LOW_AXIS (x, y).
func _arm_angles(p: FighterPose, way: Vector3, pole: Vector3, axis := LOW_AXIS) -> PackedVector3Array:
	var l1: float = _rig.arm_l1[1]
	var l2: float = _rig.arm_l2[1]
	var chest := _rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT]).basis
	var fore := _rig.fk_fore(way, pole, 1)
	var upper := (way.normalized() * clampf(way.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995) - fore * l2) / l1
	upper = upper.normalized() * chest
	var b := _bend(upper, fore * chest, axis)
	return PackedVector3Array([upper, Vector3(b.x, b.y, 0.0)])


## Writes the right arm with the upper arm along `upper` (for the chest of `p`) and the elbow at `bend` into `to`.
## `w` < 1: on the way there from the arm that is in `to` already.
func _swing_arm(p: FighterPose, upper: Vector3, bend: Vector2, axis: Vector3, to: PackedVector3Array, w: float) -> void:
	var l1: float = _rig.arm_l1[1]
	var l2: float = _rig.arm_l2[1]
	var sh := _rig.fk_shoulder(p, 1)
	var chest := _rig.fk_chest(p.v[FighterPose.HIP_POS], p.v[FighterPose.HIP_ROT], p.v[FighterPose.SPINE_ROT]).basis
	if w < 1.0:
		var now := _arm_angles(p, to[FighterPose.HAND_R] - sh, to[FighterPose.ELBOW_R], axis)
		bend = Vector2(now[1].x, now[1].y).lerp(bend, w)
		upper = now[0].slerp(upper, w)
	bend.x = maxf(bend.x, FOLD_MIN)
	var out := axis.cross(upper).normalized()
	var fore := (out * cos(bend.y) + upper.cross(out) * sin(bend.y)) * sin(bend.x) - upper * cos(bend.x)
	var hand := chest * (upper * l1 + fore * l2)
	to[FighterPose.HAND_R] = sh + hand
	to[FighterPose.ELBOW_R] = (chest * upper * l1 - hand * 0.5).normalized()


## Room for the elbow strike: the trunk of `p` comes up and back when his head is too near for the upper arm,
## and turns and leans in when it is too far. Returns the change of the spine.
func _elbow_room(p: FighterPose, head: Vector3, pinned: bool) -> Vector3:
	var far: float = _rig.arm_l1[1] + GrapplePoses.R_HEAD + GrapplePoses.R_FORE - 0.04
	var from: Vector3 = p.v[FighterPose.SPINE_ROT]
	for it in 6:
		var d := _rig.fk_shoulder(p, 1).distance_to(head)
		if d > far:
			# Whichever way brings the shoulder nearer: how much a little lean and a little turn give.
			var at: Vector3 = p.v[FighterPose.SPINE_ROT]
			var gain := Vector3.ZERO
			for axis in 2:
				p.v[FighterPose.SPINE_ROT] = at
				p.v[FighterPose.SPINE_ROT][axis] += 0.02
				gain[axis] = (d - _rig.fk_shoulder(p, 1).distance_to(head)) / 0.02
			var step := gain * ((d - far) / maxf(gain.length_squared(), 0.01))
			p.v[FighterPose.SPINE_ROT] = from + (at + step.limit_length(0.12) - from).limit_length(0.45)
		elif d < ELBOW_ROOM and not pinned:
			p.v[FighterPose.SPINE_ROT] += Vector3(-1.2, -0.5, 0.0) * minf(ELBOW_ROOM - d, 0.05)
		else:
			break
	return p.v[FighterPose.SPINE_ROT] - from


## The right elbow in two angles: how far it is open (PI = straight) and which way the forearm turns about
## the upper arm (0 = forwards or inwards, + up, - down). The turn has its seam where no arm can go, so two
## arms can be blended by it.
static func _bend(upper: Vector3, fore: Vector3, axis: Vector3) -> Vector2:
	var o := axis.cross(upper).normalized()
	return Vector2(acos(clampf(-upper.dot(fore), -1.0, 1.0)), atan2(fore.dot(upper.cross(o)), fore.dot(o)))


# --- Every frame --------------------------------------------------------------------

## Eased weights of this frame, from the simulation's state.
func update(a: CombatAnimState, t: float) -> void:
	var dt := clampf(t - _t, 0.0, 0.1)
	var fresh := t - _t > 0.2 or t < _t
	_t = t
	_see(a)
	var lean := _lean_goal(a)
	if fresh:
		_cage = lean
		_role = a.grapple_role
		_turning = false
		_set = 0.0
		_whirl = 0.0
		_deny = 0.0
		_push = 0.0
		_opp_push = 0.0
		_q.fill(0.0)
		_bump = INF
		_legs = 0.0
	var was := _cage
	_cage = move_toward(_cage, lean, LEAN_RATE * dt)
	var k := 1.0 - exp(-5.0 * dt)
	_push += (clampf(a.clinch_push, 0.0, 1.0) - _push) * k
	_opp_push += (clampf(a.opp_clinch_push, 0.0, 1.0) - _opp_push) * k
	_deny += ((1.0 if a.grapple_deny != &"" else 0.0) - _deny) * (1.0 - exp(-14.0 * dt))
	_life += dt
	if a.grapple_action != &"c_elbow":
		_aim_ok = false
	_step_turn(a, dt)
	_step_legs(a, dt)
	if a.grapple_role != _role:
		# He has the other grip now: what was the way there is the hold.
		_role = a.grapple_role
		_q.fill(0.0)
	_bump += dt
	if was > -0.85 and _cage <= -0.85:
		_bump = 0.0
		_bump_w = 1.0 if _whirl > 0.05 or _way > 0.0 else 0.6


## The partner's body in this fighter's frame (model units).
func _see(a: CombatAnimState) -> void:
	var pts := a.opp_down if a.grapple_legs != 0 else a.opp_body
	_live = a.opp_valid and pts.size() == HurtProxy.COUNT and (a.grapple == &"clinch" or a.grapple_legs != 0)
	_known.fill(0)
	if not _live:
		return
	var ks := maxf(_gp.lib.height, 0.01)
	_x = Transform3D(Basis(Vector3.UP, a.opp_yaw) * (a.opp_height / ks), a.opp_pos / ks)
	_opp = pts


## + when the partner has his back on the fence, - when he himself has, 0..1.
func _lean_goal(a: CombatAnimState) -> float:
	if a.cage_inradius <= 0.0 or not a.opp_valid:
		return 0.0
	var turn := Basis(Vector3.UP, a.self_yaw)
	return _at_fence(a.self_pos + turn * a.opp_pos, a.self_yaw + a.opp_yaw, a.cage_inradius) \
			- _at_fence(a.self_pos, a.self_yaw, a.cage_inradius)


static func _at_fence(p: Vector3, yaw: float, inradius: float) -> float:
	var best := 0.0
	for k in 8:
		var n := Vector2(sin(k * PI / 4.0), cos(k * PI / 4.0))
		var gap := inradius - (p.x * n.x + p.z * n.y)
		if gap < LEAN_FROM:
			var back := -(sin(yaw) * n.x + cos(yaw) * n.y)
			best = maxf(best, smoothstep(LEAN_FROM, LEAN_FULL, gap) * smoothstep(LEAN_ALIGN.x, LEAN_ALIGN.y, back))
	return best


func _step_turn(a: CombatAnimState, dt: float) -> void:
	var mine := a.grapple_action == &"turn"
	var his := not mine and a.opp_grapple_action == &"turn"
	var won := a.grapple_action_ok if mine else a.opp_grapple_action_ok
	if (mine or his) and not won:
		var dir := a.grapple_dir if mine else a.opp_grapple_dir
		var at := a.grapple_action_time if mine else a.opp_grapple_action_time
		var al := a.grapple_action_len if mine else a.opp_grapple_action_len
		if not _turning or mine != _mine or dir != &"":
			_mine = mine
			_off_fence = a.clinch_cage == (&"pinned" if mine else &"pressing")
			_swap = a.grapple_role == (&"held" if mine else &"control")
			if dir != &"":
				_dir = 1.0 if dir == GrappleData.LEFT else -1.0
		_turning = true
		_u = clampf(at / maxf(al, 0.01), 0.0, 1.0)
		_set = maxf(_set - 4.0 * dt, _smooth(_u / 0.7))
		_way = 0.0
		if _swap:
			var lead := 0 if (_dir > 0.0) == mine else 1
			_q[lead] = maxf(_q[lead] - 4.0 * dt, _smooth((_u - 0.08) / 0.56))
			_q[1 - lead] = maxf(_q[1 - lead] - 4.0 * dt, _smooth((_u - 0.6) / 0.38))
		return
	_turning = false
	if a.clinch_swing != 0.0:
		_way = 1.0 - absf(a.clinch_swing)
		_dir = signf(a.clinch_swing)
		_whirl = sin(PI * _way)
		_set = minf(_set, 1.0 - _smooth(_way / 0.6))
		return
	_way = 0.0
	_whirl = move_toward(_whirl, 0.0, 4.0 * dt)
	_set = move_toward(_set, 0.0, BACK_RATE * dt)
	if a.grapple_role == _role:
		for s in 2:
			_q[s] = move_toward(_q[s], 0.0, BACK_RATE * dt)


func _step_legs(a: CombatAnimState, dt: float) -> void:
	if not GrapplePoses.STRIKES.has(a.grapple_action):
		_low = _legs_dir if _legs > 0.5 and not _legs_mine else 0
	var mine := a.grapple_action == &"legs"
	if not (mine or a.opp_grapple_action == &"legs") or (a.grapple_action_ok if mine else a.opp_grapple_action_ok):
		_legs = move_toward(_legs, 0.0, BACK_RATE * dt)
		_legs_u = move_toward(_legs_u, 0.0, BACK_RATE * dt)
		return
	_legs_mine = mine
	var dir := a.grapple_dir if mine else a.opp_grapple_dir
	if dir != &"":
		_legs_dir = 1 if dir == GrappleData.LEFT else -1
	_legs_u = clampf(a.grapple_action_time / maxf(a.grapple_action_len, 0.01) if mine \
			else a.opp_grapple_action_time / maxf(a.opp_grapple_action_len, 0.01), 0.0, 1.0)
	_legs = maxf(_legs - 4.0 * dt, clampf(_legs_u / LEGS_DOWN, 0.0, 1.0))


static func _smooth(x: float) -> float:
	return smoothstep(0.0, 1.0, x)


## The hold of this frame into `out`, without strikes. After the clinch: as it was drawn last.
func hold(a: CombatAnimState, role: StringName, block: float, out: FighterPose) -> void:
	var o: Hold = holds[OPEN][role]
	if a.grapple != &"clinch":
		if _last_ok:
			out.assign(_last)
			return
		_known.fill(0)
		_live = false
	var side := PRESS if _cage > 0.0 else PIN
	var w := _smooth(absf(_cage)) if a.grapple == &"clinch" else 0.0
	w *= lerpf(LOOSE.x, 1.0, _push) if side == PRESS else lerpf(LOOSE.y, 1.0, _opp_push)
	out.assign(o.key.pose)
	var h: Hold = holds[side][role]
	if w > 0.0:
		var x := Transform3D.IDENTITY
		_gp._blend_poses(out, o.key.pose, x, h.key.pose, x, w)
		_steps(out, o, h, w)
	for s in 2:
		_arm(a, out, s, role, side, w)
	_moves(out, side, w)
	if _legs > 0.0 and a.grapple == &"clinch":
		_low_hold(a, out)
		block *= 1.0 - _smooth(_legs)
	for s in 2:
		# Never quite straight: a straight arm swings its elbow wide for every centimetre.
		var sh := _rig.fk_shoulder(out, s)
		var way: Vector3 = out.v[FighterPose.HAND_L + s] - sh
		out.v[FighterPose.HAND_L + s] = sh + way.limit_length((_rig.arm_l1[s] + _rig.arm_l2[s]) * MAX_REACH)
	if block > 0.001:
		# The guard goes where the chest is.
		var st := _gp.lib.stance
		var shift: Vector3 = (out.v[FighterPose.HIP_POS] - o.key.pose.v[FighterPose.HIP_POS]) * w
		for ch: int in GrapplePoses.ARM_CHANNELS:
			var goal: Vector3 = st.v[ch]
			if ch == FighterPose.HAND_L or ch == FighterPose.HAND_R:
				goal += shift
			out.v[ch] = (out.v[ch] as Vector3).lerp(goal, block)
	if a.grapple == &"clinch":
		_last.assign(out)
		_last_ok = true


## The leg attack over the hold in `out`: down there, holding on, and the feet leaving the mat.
func _low_hold(a: CombatAnimState, out: FighterPose) -> void:
	var who := SHOT if _legs_mine else CAUGHT
	var h: Hold = leg_holds[who][_legs_dir]
	var d := float(_legs_dir)
	var w := _smooth(_legs)
	_body.assign(out)
	_gp._blend_poses(out, _body, Transform3D.IDENTITY, h.key.pose, Transform3D.IDENTITY, w)
	for s in 2:
		# (The foot beside him first, then the other knee goes down.)
		var u := _smooth(_legs * 1.5 - (0.5 if (s == 0) != (_legs_dir > 0) else 0.0))
		var ch := FighterPose.FOOT_L + s
		var from: Vector3 = _body.v[ch]
		var to: Vector3 = h.key.pose.v[ch]
		var mid := 4.0 * u * (1.0 - u)
		out.v[ch] = from.lerp(to, u) + Vector3(0.0, mid * STEP_UP * minf(from.distance_to(to) / 0.2, 1.0), 0.0)
		if _legs_mine and s == 0 and _legs_dir > 0:
			# The foot between his feet goes round the outside of his leg, not through it.
			out.v[ch] += ROUND_HIS_LEG * mid
			out.v[FighterPose.KNEE_L] += Vector3(1.2, 0.0, 0.0) * mid
		# The hands lead, round the outside of the thighs.
		var g := _smooth(_legs * 1.3)
		ch = FighterPose.HAND_L + s
		var hand: Vector3 = _body.v[ch]
		out.v[ch] = hand.lerp(_goal(a, h, s), g) + Vector3((1.0 if s == 0 else -1.0) * (0.12 if _legs_mine else 0.05) * 4.0 * g * (1.0 - g), 0.0, 0.0)
	var f := _life * TAU
	var pull := _smooth((_legs_u - 0.3) / 0.4) * w
	var up := _smooth((_legs_u - LEGS_LIFT) / (1.0 - LEGS_LIFT)) * w
	if _legs_mine:
		# Squeezes and pulls, shoulder in his belly; then up off the knee with both thighs.
		out.v[FighterPose.HIP_POS] += Vector3(0.03 * d + 0.012 * sin(f * 0.9), 0.02 + 0.010 * sin(f * 1.8), 0.02 + 0.016 * sin(f * 1.3)) * pull
		out.v[FighterPose.SPINE_ROT] += Vector3(0.03 * sin(f * 1.3 + 0.6), d * 0.10, -d * 0.05 + 0.03 * sin(f * 0.9)) * pull
		out.v[FighterPose.HIP_POS] += Vector3(0.03 * d, 0.10, -0.02) * up
		out.v[FighterPose.HIP_ROT] += Vector3(-0.12, 0.20 * d, 0.0) * up
	else:
		# Tipped to the other side, he fights for his feet; then they go.
		var hold_on := _deny * w
		out.v[FighterPose.HIP_POS] += Vector3(0.03 * d + 0.016 * sin(f * 0.8), 0.010 * sin(f * 1.6), 0.0) * pull + Vector3(0.0, -0.05, 0.0) * hold_on
		out.v[FighterPose.SPINE_ROT] += Vector3(0.03 * sin(f * 1.1), 0.04 * sin(f * 0.7), -d * 0.14 + 0.04 * sin(f * 0.8)) * pull + Vector3(0.10, 0.0, 0.0) * hold_on
		out.v[FighterPose.HIP_POS] += Vector3(0.03 * d, -0.09, 0.0) * up
		out.v[FighterPose.SPINE_ROT] += Vector3(-0.35, 0.0, -d * 0.08) * up
		for s in 2:
			var near := (s == 1) == (_legs_dir > 0)
			var lift := _smooth(up * (1.2 if near else 1.0) - (0.0 if near else 0.2))
			out.v[FighterPose.FOOT_L + s] += Vector3(-0.05 * d, 0.10, 0.10) * lift
			out.v[FighterPose.FOOT_L_ROT + s] += Vector3(-0.25, 0.0, 0.0) * lift


## The fall after the leg attack, `u` 0..1, over the keys in `out` with the root `xf`; returns the root.
func fall(a: CombatAnimState, out: FighterPose, xf: Transform3D, u: float) -> Transform3D:
	_see(a)
	var frame := _gp._frame * xf
	var home := frame.affine_inverse()
	var top := a.grapple_role == &"top"
	if u < _fell:
		for s in 2:
			_stood[s] = frame * out.v[FighterPose.FOOT_L + s]
	_fell = u if u < 1.0 else INF
	if top:
		# The feet stay where they are until they step.
		for s in 2:
			var step: Vector2 = FALL_STEPS[s if a.grapple_legs > 0 else 1 - s]
			var w := _smooth((u - step.x) / (step.y - step.x))
			var from := home * _stood[s]
			out.v[FighterPose.FOOT_L + s] = from.lerp(out.v[FighterPose.FOOT_L + s], w) + Vector3(0.0, 4.0 * w * (1.0 - w) * STEP_UP, 0.0)
	else:
		xf = _off_wall(a, out, xf, u)
		home = (_gp._frame * xf).affine_inverse()
	var let_go := FALL_HOLD if top else FALL_CLING
	var on := 1.0 - _smooth((u - let_go.x) / (let_go.y - let_go.x))
	if on > 0.0 and _live:
		var h: Hold = leg_holds[SHOT if top else CAUGHT][a.grapple_legs]
		var back_to := xf.affine_inverse()
		for s in 2:
			var ch := FighterPose.HAND_L + s
			var goal := back_to * (_x * (_part(h.part[s]) * h.at[s]))
			var sh := _rig.fk_shoulder(out, s)
			goal = sh + (goal - sh).limit_length((_rig.arm_l1[s] + _rig.arm_l2[s]) * MAX_REACH)
			out.v[ch] = (out.v[ch] as Vector3).lerp(goal, on)
	return xf


## Falling he slides down the fence: trunk and head stay in front of it, at first his back stays on it.
func _off_wall(a: CombatAnimState, out: FighterPose, xf: Transform3D, u: float) -> Transform3D:
	if a.cage_inradius <= 0.0:
		return xf
	var pts := PackedVector3Array()
	_rig.apply(out)
	_rig.body_points(pts)
	var ks := maxf(_gp.lib.height, 0.01)
	var turn := Basis(Vector3.UP, a.self_yaw)
	for k in 8:
		var n := Vector3(sin(k * PI / 4.0), 0.0, cos(k * PI / 4.0))
		var gap := (a.cage_inradius - a.self_pos.dot(n)) / ks
		if gap > 1.6:
			continue
		var m := n * turn
		var far := -INF
		for i: int in FALL_SKIN:
			far = maxf(far, (xf * pts[i]).dot(m) + float(FALL_SKIN[i]))
		var over := far + FENCE_SKIN - gap
		if over < 0.0:
			# (Only the panel at his back: he stands within its length.)
			over *= (1.0 - _smooth(u / 0.4)) * _smooth((LEAN_FROM - gap) / 0.2)
		xf.origin -= m * clampf(over, -0.10, 0.35)
	return xf


## One foot after the other goes to its place at the fence.
func _steps(out: FighterPose, o: Hold, h: Hold, w: float) -> void:
	for s in 2:
		var u := _smooth(clampf(w * 1.7 - 0.7 * float(s), 0.0, 1.0))
		var from: Vector3 = o.key.pose.v[FighterPose.FOOT_L + s]
		var to: Vector3 = h.key.pose.v[FighterPose.FOOT_L + s]
		out.v[FighterPose.FOOT_L + s] = from.lerp(to, u) + Vector3(0.0, 4.0 * u * (1.0 - u) * STEP_UP, 0.0)
		out.v[FighterPose.FOOT_L_ROT + s] = (o.key.pose.v[FighterPose.FOOT_L_ROT + s] as Vector3).lerp(h.key.pose.v[FighterPose.FOOT_L_ROT + s], u)


## Arm `s`: the grip of this role here, on its way to the other role's grip by _q.
func _arm(a: CombatAnimState, out: FighterPose, s: int, role: StringName, side: int, w: float) -> void:
	var sg := 1.0 if s == 0 else -1.0
	var hand := _grip_at(a, role, side, w, s)
	var q := _q[s]
	if q > 0.0:
		var other := &"held" if role == &"control" else &"control"
		var to := _grip_at(a, other, side, w, s)
		# Into the better grip the hand comes up inside, between his arms and past the own chin; out of
		# it, it is pushed off to the outside and goes in under his arm.
		var chest := _rig.fk_chest(out.v[FighterPose.HIP_POS], out.v[FighterPose.HIP_ROT], out.v[FighterPose.SPINE_ROT])
		var mid := chest * (Vector3(0.10 * sg, 0.10, 0.22) if role == &"held" else Vector3(0.36 * sg, 0.02, 0.27))
		if w > 0.0:
			mid = mid.lerp(hand.lerp(to, 0.5) + chest.basis.x * (0.16 * sg), w)
		var m := mid * 2.0 - (hand + to) * 0.5
		var n := 1.0 - q
		hand = hand * (n * n) + m * (2.0 * q * n) + to * (q * q)
		var ho: Hold = holds[OPEN][other]
		var hs: Hold = holds[side][other]
		for ch: int in [FighterPose.ELBOW_L + s, FighterPose.WRIST_L + s, FighterPose.CLAV_L + s]:
			var v: Vector3 = (ho.key.pose.v[ch] as Vector3).lerp(hs.key.pose.v[ch], w)
			var v0: Vector3 = out.v[ch]
			out.v[ch] = v0.normalized().slerp(v.normalized(), q) if ch == FighterPose.ELBOW_L + s else v0.lerp(v, q)
	out.v[FighterPose.HAND_L + s] = hand


## Glove goal of arm `s` for `role`, between the open grip and the one at the fence.
func _grip_at(a: CombatAnimState, role: StringName, side: int, w: float, s: int) -> Vector3:
	var p0 := _goal(a, holds[OPEN][role], s)
	if w <= 0.0:
		return p0
	var p1 := _goal(a, holds[side][role], s)
	return p0.lerp(p1, w) + Vector3((1.0 if s == 0 else -1.0) * 0.10 * 4.0 * w * (1.0 - w) * minf(p0.distance_to(p1) / 0.25, 1.0), 0.0, 0.0)


func _goal(a: CombatAnimState, h: Hold, s: int) -> Vector3:
	if _live:
		return _x * (_part(h.part[s]) * h.at[s])
	var k := h.key
	var v: Vector3 = k.pose.v[FighterPose.HAND_L + s]
	if a.opp_valid and _gp.lib.height > 0.0:
		# Without a drawn partner: the grip for his size (GrapplePoses._apply_grip_fix).
		var root := Vector3(0.0, 0.0, GrapplePoses.LAYOUT[&"clinch"].x)
		v = (root + (v - root) * (a.opp_height if a.opp_height > 0.0 else _gp.lib.height)) / _gp.lib.height
	return v


func _part(part: int) -> Transform3D:
	if _known[part] == 0:
		_frames[part] = part_frame(part, _opp)
		_known[part] = 1
	return _frames[part]


## What both do on top of the hold.
func _moves(out: FighterPose, side: int, w: float) -> void:
	var d := _dir
	# Pushing and holding against it: never still.
	if w > 0.0:
		var f := _life * TAU
		if side == PRESS:
			var on := w * _push
			out.v[FighterPose.HIP_POS] += Vector3(0.012 * sin(f * 0.31), 0.010 * sin(f * 0.62), 0.014 * sin(f * 0.83)) * on
			out.v[FighterPose.SPINE_ROT] += Vector3(0.02 * sin(f * 0.83 + 0.6), 0.05 * sin(f * 0.31), 0.03 * sin(f * 0.47)) * on
		else:
			out.v[FighterPose.HIP_POS] += Vector3(0.022 * sin(f * 0.37), -0.012 + 0.010 * sin(f * 0.74), 0.0) * w
			out.v[FighterPose.SPINE_ROT] += Vector3(0.02 * sin(f * 0.53), 0.05 * sin(f * 0.37 + 0.9), 0.05 * sin(f * 0.37)) * w
			out.v[FighterPose.NECK_ROT] += Vector3(0.05 * sin(f * 0.29), 0.10 * sin(f * 0.23), 0.0) * w
	# Holding against a turn: hips down and under him.
	if _deny > 0.01:
		out.v[FighterPose.HIP_POS] += Vector3(0.0, -0.05, -0.02) * _deny
		out.v[FighterPose.SPINE_ROT] += Vector3(0.10, 0.0, 0.0) * _deny
	var s := _set
	var e := _whirl
	if _off_fence and (s > 0.0 or e > 0.0):
		var coil := 4.0 * s * (1.0 - s) if _turning else 0.0
		if _mine:
			# Hips off the fence and out to the side he goes, a step with the outer foot, one shoulder pulls
			# him past; in the swing he leads and leans away from him.
			out.v[FighterPose.HIP_POS] += Vector3(-0.06 * d, -0.03, 0.08) * s + Vector3(0.0, -0.05, -0.04) * e
			out.v[FighterPose.HIP_ROT] += Vector3(0.0, d * (0.20 * s - 0.10 * coil + 0.24 * e), 0.0)
			out.v[FighterPose.SPINE_ROT] += Vector3(0.06 * s - 0.10 * e, d * (0.20 * s - 0.16 * coil + 0.28 * e), -d * (0.10 * s + 0.12 * e))
			out.v[FighterPose.NECK_ROT] += Vector3(0.0, d * (0.15 * s + 0.30 * e), 0.0)
			var o := 1 if d > 0.0 else 0
			var u := _smooth((s - 0.25) / 0.6)
			out.v[FighterPose.FOOT_L + o] += Vector3(-0.09 * d * u, 4.0 * u * (1.0 - u) * STEP_UP if _turning else 0.0, 0.08 * u)
		else:
			# He is stood up, then dragged round: the shoulders go first, bent forward, the feet catch up.
			out.v[FighterPose.HIP_POS] += Vector3(0.0, 0.015, -0.03) * s + Vector3(0.0, -0.04, 0.05) * e
			out.v[FighterPose.HIP_ROT] += Vector3(-0.05 * s, -d * 0.20 * e, 0.0)
			out.v[FighterPose.SPINE_ROT] += Vector3(-0.06 * s + 0.20 * e, d * (0.14 * s + 0.18 * e), d * (0.06 * s + 0.14 * e))
			out.v[FighterPose.NECK_ROT] += Vector3(0.12 * e, -d * 0.18 * e, 0.0)
	elif _swap and (_q[0] > 0.0 or _q[1] > 0.0):
		# The fight for the grip: the shoulder of the arm that goes in leads, first the one, then the other.
		var l := 4.0 * _q[0] * (1.0 - _q[0])
		var r := 4.0 * _q[1] * (1.0 - _q[1])
		var g := 1.0 if _mine else 0.6
		out.v[FighterPose.SPINE_ROT] += Vector3(-0.07 * (l + r), 0.20 * (r - l), 0.07 * (l - r)) * g
		out.v[FighterPose.HIP_POS] += Vector3(0.025 * (r - l), -0.015 * (l + r), -0.025 * (l + r)) * g
	# His back hits the fence.
	if _bump < BUMP_TIME:
		var b := _bump_w * _smooth(_bump / 0.05) * pow(1.0 - _bump / BUMP_TIME, 2.0)
		out.v[FighterPose.SPINE_ROT] += Vector3(-0.16, 0.0, 0.0) * b
		out.v[FighterPose.NECK_ROT] += Vector3(-0.30, 0.0, 0.0) * b
		out.v[FighterPose.HIP_POS] += Vector3(0.0, -0.035, 0.0) * b


# --- The fence ------------------------------------------------------------------------

## The fence is a wall: `p` (the finished pose) stays in front of it with trunk, elbows and hands, and the
## back of the one who is pressed lies on it, whoever the two are and whatever they do.
func fence(a: CombatAnimState, p: FighterPose) -> void:
	back = 0.0
	_wall = Vector3.ZERO
	if a.grapple_legs != 0 and a.grapple_role == &"bottom":
		back = 1.0 - _smooth(a.grapple_time / (GrappleData.LEGS_FALL_TIME * 0.5))
	if a.grapple != &"clinch" or a.cage_inradius <= 0.0:
		return
	var n := Vector3.ZERO
	var gap := INF
	for k in 8:
		var m := Vector3(sin(k * PI / 4.0), 0.0, cos(k * PI / 4.0))
		var g := a.cage_inradius - a.self_pos.dot(m)
		if g < gap:
			gap = g
			n = m
	var ks := maxf(_gp.lib.height, 0.01)
	gap /= ks
	if gap > 1.8:
		return
	back = _smooth(maxf(-_cage, 0.0))
	n = Basis(Vector3.UP, -a.self_yaw) * n
	var hip: Vector3 = p.v[FighterPose.HIP_POS] + p.v[FighterPose.ADD_HIP_POS]
	var turn: Vector3 = p.v[FighterPose.HIP_ROT] + p.v[FighterPose.ADD_HIP_ROT]
	var chest := _rig.fk_chest(hip, turn, p.v[FighterPose.SPINE_ROT] + p.v[FighterPose.ADD_SPINE_ROT])
	var pelvis := Transform3D(Basis.from_euler(turn, EULER_ORDER_YXZ), hip)
	var p0 := _rig.rest_g[_rig.b_pelvis].origin
	var c0 := _rig.rest_g[_rig.b_spine[2]].origin
	var far := -INF
	for i in 2:
		far = maxf(far, _rig.fk_shoulder_at(chest, p.v[FighterPose.CLAV_L + i], i).dot(n) + BodyCollision.RADIUS[BodyCollision.UPPER_L])
		far = maxf(far, (pelvis * (BodyCollision.REST_PELVIS[i] - p0)).dot(n) + BodyCollision.RADIUS[BodyCollision.PELVIS])
		far = maxf(far, (chest * (BodyCollision.REST_CHEST[i] - c0)).dot(n) + BodyCollision.RADIUS[BodyCollision.CHEST])
	var over := far + FENCE_SKIN - gap
	over = clampf(over if over > 0.0 else over * back, -0.08, 0.2)
	p.v[FighterPose.HIP_POS] -= n * over
	_wall = n
	_wall_at = gap - FENCE_SKIN
	for s in 2:
		var foot: Vector3 = p.v[FighterPose.FOOT_L + s]
		p.v[FighterPose.FOOT_L + s] = foot - n * maxf(foot.dot(n) + FOOT_DEEP - _wall_at, 0.0)
	fence_arms(p)


## The arms again: the eased turn of the elbows (FighterAnimator._ease_limbs) does not know the fence.
func fence_arms(p: FighterPose) -> void:
	if _wall == Vector3.ZERO:
		return
	# (Goals of the arms are carried along by what is added to the trunk, FighterRig.apply.)
	var hip: Vector3 = p.v[FighterPose.HIP_POS]
	var turn: Vector3 = p.v[FighterPose.HIP_ROT]
	var bend: Vector3 = p.v[FighterPose.SPINE_ROT]
	var from := _rig.fk_chest(hip, turn, bend)
	var chest := _rig.fk_chest(hip + p.v[FighterPose.ADD_HIP_POS], turn + p.v[FighterPose.ADD_HIP_ROT], bend + p.v[FighterPose.ADD_SPINE_ROT])
	var carry := chest * from.affine_inverse()
	var home := carry.affine_inverse()
	for s in 2:
		var hand: Vector3 = carry * p.v[FighterPose.HAND_L + s]
		hand -= _wall * maxf(hand.dot(_wall) + GLOVE_DEEP - _wall_at, 0.0)
		p.v[FighterPose.HAND_L + s] = home * hand
		p.v[FighterPose.ELBOW_L + s] = home.basis * _elbow_off(_rig.fk_shoulder_at(chest, p.v[FighterPose.CLAV_L + s], s), hand,
				carry.basis * p.v[FighterPose.ELBOW_L + s], s, _wall, _wall_at - BodyCollision.RADIUS[BodyCollision.UPPER_L])


## The elbow direction `pole`, turned round the line shoulder-hand as far as the elbow needs to stay on this
## side of the plane (normal `n`, distance `lim`).
func _elbow_off(sh: Vector3, hand: Vector3, pole: Vector3, s: int, n: Vector3, lim: float) -> Vector3:
	var l1 := _rig.arm_l1[s]
	var l2 := _rig.arm_l2[s]
	var way := hand - sh
	var d := clampf(way.length(), absf(l1 - l2) + 1e-3, (l1 + l2) * 0.9995)
	var u := way.normalized()
	var v := (pole - u * u.dot(pole)).normalized()
	var c := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var r := l1 * sqrt(1.0 - c * c)
	var np := n - u * u.dot(n)
	var steep := np.length()
	if r < 0.02 or steep < 0.05:
		return pole
	np /= steep
	var most := (lim - (sh + u * (c * l1)).dot(n)) / (r * steep)
	var now := v.dot(np)
	if now < most - 0.5:
		return pole
	# Near the fence rather downwards than upwards, so that an elbow that would point straight at it does not
	# change sides.
	v += Vector3.DOWN * minf((now - most + 0.5) * 1.2, 0.6)
	v = (v - u * u.dot(v)).normalized()
	now = v.dot(np)
	if now <= most:
		return v
	most = maxf(most, -0.3)
	var t := v - np * now
	if t.length_squared() < 1e-6:
		t = u.cross(np)
	return np * most + t.normalized() * sqrt(1.0 - most * most)


# --- Strikes and actions --------------------------------------------------------------

## Strike `id` over the hold in `out`: weight `w`, `e` = way from the wind-up to the impact. False when
## the partner's drawn body is not known (GrapplePoses plays the keys as they are).
func strike(a: CombatAnimState, id: StringName, w: float, e: float, out: FighterPose) -> bool:
	if not _live:
		return false
	var side := OPEN if absf(_cage) < 0.5 else (PRESS if _cage > 0.0 else PIN)
	var h: Hold = leg_holds[CAUGHT][1] if _low != 0 else holds[side][a.grapple_role]
	var pinned := side == PIN or _low != 0
	# (His head is at the left hip: the same with the left arm.)
	var mirror := Vector3(1.0, 1.0, 1.0)
	if _low < 0:
		mirror.x = -1.0
		_mirror(out)
	var keys: Array = h.strikes[id]
	_k.lerp_poses((keys[0] as GrapplePoses.GKey).pose, (keys[1] as GrapplePoses.GKey).pose, e)
	# To where his head / belly really is.
	var knee := id == &"knee"
	var elbow := id == &"c_elbow"
	var down := _low != 0 and id == &"short_punch"
	var at := (_opp[HurtProxy.P_ABD_A] + _opp[HurtProxy.P_ABD_B]) * 0.5 if knee else (_opp[HurtProxy.P_HEAD_A] + _opp[HurtProxy.P_HEAD_B]) * 0.5
	at = _x * at * mirror
	var off := (at - (h.belly if knee else h.head)) * e
	if knee:
		off = Vector3(off.x, 0.0, off.z).limit_length(0.08)
		_k.v[FighterPose.FOOT_R] += off
		_k.v[FighterPose.HIP_POS] += off
	elif elbow or down:
		_body.assign(out)
		for ch: int in [FighterPose.HIP_POS, FighterPose.HIP_ROT, FighterPose.SPINE_ROT]:
			_body.v[ch] += _k.v[ch] - (h.key.pose.v[ch] as Vector3)
		_body.v[FighterPose.CLAV_R] = _k.v[FighterPose.CLAV_R]
		if not _aim_ok:
			# (After the contact the head flies off, the arm does not follow it.)
			_aim = at
			_aim_ok = e >= 1.0
		if elbow:
			# The trunk turns and leans in for what the upper arm lacks.
			_k.v[FighterPose.SPINE_ROT] += _elbow_room(_body, _aim, pinned) * e
	else:
		_k.v[FighterPose.HAND_R] += off.limit_length(0.2)
	for ch in FighterPose.COUNT:
		if not ch in GrapplePoses.ARM_CHANNELS:
			out.v[ch] += (_k.v[ch] - (h.key.pose.v[ch] as Vector3)) * w
		elif not knee and (ch - FighterPose.CLAV_L) % 2 == 1:
			var v0: Vector3 = out.v[ch]
			var v1: Vector3 = _k.v[ch]
			if (elbow or down) and (ch == FighterPose.ELBOW_R or ch == FighterPose.HAND_R):
				continue
			out.v[ch] = v0.normalized().slerp(v1.normalized(), w) if ch == FighterPose.ELBOW_R else v0.lerp(v1, w)
	if elbow:
		_elbow_arm(out, _aim, CAUGHT_PLACE if _low != 0 else side, e, out.v, w)
	elif down:
		_punch_arm(out, _aim, e, out.v, w)
	if _low < 0:
		_mirror(out)
	return true


## Left and right of a pose changed over.
static func _mirror(p: FighterPose) -> void:
	for ch: int in [FighterPose.CLAV_L, FighterPose.HAND_L, FighterPose.ELBOW_L, FighterPose.WRIST_L,
			FighterPose.FOOT_L, FighterPose.KNEE_L, FighterPose.FOOT_L_ROT]:
		var l: Vector3 = p.v[ch]
		p.v[ch] = p.v[ch + 1]
		p.v[ch + 1] = l
	for ch: int in [FighterPose.HIP_POS, FighterPose.HAND_L, FighterPose.HAND_R, FighterPose.ELBOW_L, FighterPose.ELBOW_R,
			FighterPose.WRIST_L, FighterPose.WRIST_R, FighterPose.FOOT_L, FighterPose.FOOT_R, FighterPose.KNEE_L,
			FighterPose.KNEE_R, FighterPose.ADD_HIP_POS]:
		p.v[ch] *= Vector3(-1.0, 1.0, 1.0)
	for ch: int in [FighterPose.HIP_ROT, FighterPose.SPINE_ROT, FighterPose.NECK_ROT, FighterPose.FOOT_L_ROT,
			FighterPose.FOOT_R_ROT, FighterPose.ADD_HIP_ROT, FighterPose.ADD_SPINE_ROT]:
		p.v[ch] *= Vector3(1.0, -1.0, -1.0)
	var m: Vector3 = p.v[FighterPose.MISC]
	p.v[FighterPose.MISC] = Vector3(m.x, m.z, m.y)
	var t: Vector3 = p.v[FighterPose.TOES]
	p.v[FighterPose.TOES] = Vector3(t.y, t.x, t.z)


## A break or trip (`k`, written for the open hold) as a change of the hold the pair is in.
func act(a: CombatAnimState, k: GrapplePoses.GKey, w: float, out: FighterPose, off_him: bool) -> void:
	# (The trip goes on for a moment when he is down already.)
	var o: Hold = holds[OPEN][a.grapple_role if holds[OPEN].has(a.grapple_role) else _role]
	var pin := _smooth(maxf(-_cage, 0.0))
	for ch in FighterPose.COUNT:
		if ch in GrapplePoses.ARM_CHANNELS and off_him:
			var v0: Vector3 = out.v[ch]
			var v1: Vector3 = k.pose.v[ch]
			if ch == FighterPose.HAND_L or ch == FighterPose.HAND_R:
				if _live:
					# Both hands flat on his chest.
					v1 = _x * (_part(CHEST) * Vector3(-0.12 if ch == FighterPose.HAND_L else 0.12, 0.04, 0.17))
			out.v[ch] = v0.normalized().slerp(v1.normalized(), w) if ch == FighterPose.ELBOW_L or ch == FighterPose.ELBOW_R else v0.lerp(v1, w)
			continue
		var dv := (k.pose.v[ch] as Vector3) - (o.key.pose.v[ch] as Vector3)
		if ch == FighterPose.HIP_POS:
			dv.z = lerpf(dv.z, maxf(dv.z, 0.0), pin)
		out.v[ch] += dv * w
