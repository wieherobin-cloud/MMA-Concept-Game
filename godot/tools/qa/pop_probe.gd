class_name PopProbe
extends RefCounted
## Jumps of the drawn bodies from one frame to the next, in the real simulation (two Fighter
## nodes, combat and grapple systems, body collision, 60 frames per second): how far a joint
## goes and how far an arm bone turns in a single frame (tests/test_anim_pops.gd; command line:
## tools/qa/qa_pops.gd).

const DT := 1.0 / 60.0
## Frames at the start of a scene that are not measured (the bodies settle).
const SKIP := 12
const POINTS: Array[String] = ["fist_l", "fist_r", "elbow_l", "elbow_r", "knee_l", "knee_r",
		"ankle_l", "ankle_r", "head", "pelvis"]
const BONES: Array[String] = ["upper_l", "upper_r", "fore_l", "fore_r", "hand_l", "hand_r"]


## A scripted fight: `script` is called with (scene, red, blue) before every step.
class Scene extends HurtScenarios:
	var script_fn := Callable()

	func _script(r: Fighter, b: Fighter) -> void:
		if script_fn.is_valid():
			_move(r, 0.0, 0.0)
			_move(b, 0.0, 0.0)
			script_fn.call(self, r, b)
		else:
			super(r, b)

	func at(when: float) -> bool:
		return _at(when)

	func move(f: Fighter, fwd: float, right: float, fast := false) -> void:
		_move(f, fwd, right, fast)

	func strike(f: Fighter, id: StringName, body := false) -> void:
		_strike(f, id, body)


## One fighter, frame by frame, in the world.
class Track:
	var pts: Array[PackedVector3Array] = []
	var rot: Array[Array] = []
	var tag := PackedStringArray()


var tracks: Array[Track] = [Track.new(), Track.new()]
## Frame-by-frame call back (scene, frame) for pictures and extra measurements.
var each := Callable()


## Runs `sc` (started) for `seconds` and records both fighters.
func run(sc: HurtScenarios, seconds: float, collide := true) -> void:
	tracks = [Track.new(), Track.new()]
	var bc := BodyCollision.new()
	for k in int(round(seconds / DT)):
		sc.step()
		if collide:
			bc.resolve(sc.red.visual, sc.blue.visual, DT)
		for i in 2:
			_record(tracks[i], sc.red if i == 0 else sc.blue, sc)
		if each.is_valid():
			each.call(sc, k)


func _record(tr: Track, f: Fighter, sc: HurtScenarios) -> void:
	var v := f.visual
	var xf := f.transform * v.transform * v.model.transform
	var rig := v.rig
	var p := PackedVector3Array()
	for a: Array[Vector3] in [rig.fist_pos, rig.elbow_pos, rig.knee_pos, rig.ankle_pos]:
		p.append(xf * a[0])
		p.append(xf * a[1])
	p.append(xf * rig.head_pos)
	p.append(xf * rig.pelvis_pos)
	tr.pts.append(p)
	var q: Array[Quaternion] = []
	for bones: PackedInt32Array in [rig.b_upper, rig.b_lower, rig.b_hand]:
		for s in 2:
			q.append((xf.basis * bone_basis(v.skeleton, bones[s])).get_rotation_quaternion())
	tr.rot.append(q)
	tr.tag.append(HurtScenarios.category(f, sc.combat.grapple))


## Rotation of a bone in model space, from its current local pose (see test_character.gd).
static func bone_basis(sk: Skeleton3D, b: int) -> Basis:
	var t := sk.get_bone_pose(b).basis
	var p := sk.get_bone_parent(b)
	while p >= 0:
		t = sk.get_bone_pose(p).basis * t
		p = sk.get_bone_parent(p)
	return t


## Largest turn of an arm bone in one frame, in degrees. {deg, bone, frame, who, tag}
func worst_turn(who := -1, from := SKIP, to := 1 << 30) -> Dictionary:
	var o := { deg = 0.0, bone = "", frame = -1, who = -1, tag = "" }
	for i in 2:
		if who >= 0 and i != who:
			continue
		for k in range(maxi(from, 1), mini(to, tracks[i].rot.size())):
			for b in BONES.size():
				var d := turn(i, b, k)
				if d > o.deg:
					o = { deg = d, bone = BONES[b], frame = k, who = i, tag = tracks[i].tag[k] }
	return o


## Largest way of one of `points` in one frame (m). {m, point, frame, who, tag}
func worst_step(points: Array, who := -1, from := SKIP, to := 1 << 30) -> Dictionary:
	return _worst(points, who, from, to, step)


## Largest change of the way per frame (m): a jump out of rest, not the speed of a strike.
func worst_jolt(points: Array, who := -1, from := SKIP, to := 1 << 30) -> Dictionary:
	return _worst(points, who, from, to, jolt)


func _worst(points: Array, who: int, from: int, to: int, f: Callable) -> Dictionary:
	var o := { m = 0.0, point = "", frame = -1, who = -1, tag = "" }
	for i in 2:
		if who >= 0 and i != who:
			continue
		for k in range(maxi(from, 2), mini(to, tracks[i].pts.size())):
			for name: String in points:
				var d: float = f.call(i, POINTS.find(name), k)
				if d > o.m:
					o = { m = d, point = name, frame = k, who = i, tag = tracks[i].tag[k] }
	return o


## Turn of arm bone `b` of fighter `i` from frame k - 1 to k (degrees).
func turn(i: int, b: int, k: int) -> float:
	var q0: Quaternion = tracks[i].rot[k - 1][b]
	var q1: Quaternion = tracks[i].rot[k][b]
	return rad_to_deg(2.0 * acos(clampf(absf(q0.dot(q1)), 0.0, 1.0)))


func step(i: int, p: int, k: int) -> float:
	return tracks[i].pts[k][p].distance_to(tracks[i].pts[k - 1][p])


func jolt(i: int, p: int, k: int) -> float:
	var t := tracks[i].pts
	return (t[k][p] - t[k - 1][p] * 2.0 + t[k - 2][p]).length()
