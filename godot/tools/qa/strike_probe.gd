class_name StrikeProbe
extends RefCounted
## One strike in the real simulation against a drawn opponent: how it lands, measured on the
## BodyCollision capsules of both drawn bodies (tools/qa/qa_strike.gd, tests/test_anim_quality.gd).

const DT := 1.0 / 60.0
const SETTLE := 0.5

var low := false
var guard := false
## Body parts to print every step (see qa_strike.gd).
var trace := PackedStringArray()


class Scene extends HurtScenarios:
	var id: StringName
	var low := false
	var guard := false

	func _script(r: Fighter, b: Fighter) -> void:
		b.commands.block = guard
		if _at(SETTLE):
			_strike(r, id, low)


## Two real fighters `d` m apart; the striker (red) throws `id` after SETTLE s.
func open(root: Node, id: StringName, r: StringName, b: StringName, d: float) -> Scene:
	var s := Scene.new()
	s.id = id
	s.low = low
	s.guard = guard
	s.start(root, r, b, &"strikes", false)
	s.red.movement.reset(-d / 2.0, 0.0, PI / 2.0)
	s.blue.movement.reset(d / 2.0, 0.0, -PI / 2.0)
	return s


## Runs one strike. {gap, pen, pair, up_shoulder, up_fist, hit, text}
func measure(root: Node, id: StringName, r: StringName, b: StringName, d: float) -> Dictionary:
	var s := open(root, id, r, b, d)
	var bc := BodyCollision.new()
	var def: Dictionary = StrikeData.STRIKES[id]
	var o := { gap = NAN, pen = 0.0, pair = "", up_shoulder = 0.0, up_fist = 0.0, hit = false }
	var began := false
	while s.t < SETTLE + 1.6:
		s.step()
		bc.resolve(s.red.visual, s.blue.visual, DT)
		var c: FighterCombatState = s.red.combat
		if c.strike == &"":
			if began:
				break
			continue
		began = true
		if bc.worst_inter > o.pen:
			o.pen = bc.worst_inter
			o.pair = "%s @%.2fs %s" % [BodyCollision.pair_name(bc.worst_inter_pair[0], bc.worst_inter_pair[1]), c.elapsed, c.phase]
		if not trace.is_empty():
			var line := "  %.3f %-8s pen %4.1f %-20s" % [c.elapsed, c.phase, bc.worst_inter * 100.0,
					BodyCollision.pair_name(bc.worst_inter_pair[0], bc.worst_inter_pair[1])]
			var inv := (BodyCollision.world_xf(s.red) as Transform3D).affine_inverse()
			for n in trace:
				var bd := bc._bodies[0 if n.begins_with("r") else 1]
				var q := inv * bd.a[int(n.substr(1))]
				var e := inv * bd.b[int(n.substr(1))]
				line += "  %s %.2f %.2f %.2f > %.2f %.2f %.2f" % [n, q.x, q.y, q.z, e.x, e.y, e.z]
			print(line)
		if c.has_hit and not o.hit:
			o.hit = true
			o.gap = _gap(bc, def)
			var rig := s.red.visual.rig
			var side := 0 if String(def.limb).ends_with("_l") else 1
			o.up_shoulder = rig.elbow_pos[side].y - rig.shoulder_pos[side].y
			o.up_fist = rig.elbow_pos[side].y - rig.fist_pos[side].y
	s.finish()
	o.text = "%-10s %-8s > %-8s %.2f m  %s  gap %+5.1f  pen %4.1f %-34s elbow %+5.1f sh %+5.1f fist" % [id, r, b, d,
			"hit " if o.hit else "MISS", o.gap * 100.0, o.pen * 100.0, o.pair, o.up_shoulder * 100.0, o.up_fist * 100.0]
	return o


## Striking part (glove, forearm end, shin and foot) to the nearest part of the opponent (m).
static func _gap(bc: BodyCollision, def: Dictionary) -> float:
	var side := 0 if String(def.limb).ends_with("_l") else 1
	var parts: Array[int] = [BodyCollision.GLOVE_L + side]
	if def.kind == &"kick":
		parts = [BodyCollision.SHIN_L + side, BodyCollision.FOOT_L + side]
	elif def.limb == &"elbow_r":
		parts = [BodyCollision.FORE_L + side, BodyCollision.UPPER_L + side]
	var x := bc._bodies[0]
	var y := bc._bodies[1]
	var d := INF
	for i in parts:
		for j in BodyCollision.N:
			d = minf(d, bc._seg_seg(x.a[i], x.b[i], y.a[j], y.b[j]) - x.r[i] - y.r[j])
	return d
