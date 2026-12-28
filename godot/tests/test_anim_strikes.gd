extends TestCase
## Strike technique checks (PoseLibrary key poses as played by FighterAnimator, measured on
## the skeleton's actual bone poses, no opponent): body rotation, support-foot pivot, rear
## heel, guard hand at the jaw, hook elbow, uppercut dip, kick lean / counter-balance arm and
## nothing below the mat. Every test prints its numbers (same file measures before / after).
##
## Angles: yaw + = turned to the fighter's LEFT (model frame: x = left, z = forward).

const TC := preload("res://tests/test_character.gd")
const DT := 1.0 / 120.0
const ARCHS: Array[StringName] = [&"striker", &"wrestler", &"bjj"]
const PUNCHES: Array[StringName] = [&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut"]
const KICKS: Array[StringName] = [&"leg_kick", &"body_kick", &"head_kick"]


func _make(archetype: StringName) -> FighterVisual:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[archetype])
	v.animator.idle_enabled = false
	return v


static func _p(v: FighterVisual, b: int) -> Vector3:
	return TC.pose_global(v.skeleton, b).origin


## Facing yaw of the line from the right to the left joint (hips: thighs, shoulders: arms).
static func line_yaw(l: Vector3, r: Vector3) -> float:
	var d := l - r
	return rad_to_deg(atan2(-d.z, d.x))


static func hip_yaw(v: FighterVisual) -> float:
	return line_yaw(_p(v, v.rig.b_thigh[0]), _p(v, v.rig.b_thigh[1]))


static func shoulder_yaw(v: FighterVisual) -> float:
	return line_yaw(_p(v, v.rig.b_upper[0]), _p(v, v.rig.b_upper[1]))


## Toe direction of a foot (ankle -> ball) as yaw, + = toes turned to the fighter's left.
static func foot_yaw(v: FighterVisual, s: int) -> float:
	var d := _p(v, v.rig.b_ball[s]) - _p(v, v.rig.b_foot[s])
	return rad_to_deg(atan2(d.x, d.z))


## Torso lean from vertical (pelvis -> neck), degrees, and its direction.
static func torso_vec(v: FighterVisual) -> Vector3:
	return (_p(v, v.rig.b_neck) - _p(v, v.rig.b_pelvis)).normalized()


## Jaw point: a little in front of and below the head bone.
static func jaw(v: FighterVisual) -> Vector3:
	var h := TC.pose_global(v.skeleton, v.rig.b_head)
	return h.origin + Vector3(0.0, 0.02, 0.07)


static func fist(v: FighterVisual, s: int) -> Vector3:
	return TC.pose_global(v.skeleton, v.rig.b_hand[s]) * Vector3(0.0, FighterRig.FIST_OFFSET, 0.0)


static func _settle(v: FighterVisual, a: CombatAnimState, frames := 40) -> void:
	for k in frames:
		v.update_visual(1.0 / 60.0, 0.0, 0.0, a)


## Plays one strike from guard back to guard and records the measurements.
static func measure(v: FighterVisual, id: StringName, body := false) -> Dictionary:
	var def: Dictionary = StrikeData.STRIKES[id]
	var a := CombatAnimState.new()
	_settle(v, a)
	var side := 0 if (def.limb == &"hand_l" or def.limb == &"foot_l") else 1
	var off := 1 - side
	var st_hip := hip_yaw(v)
	var st_sh := shoulder_yaw(v)
	var st_pel := _p(v, v.rig.b_pelvis)
	var st_foot := [foot_yaw(v, 0), foot_yaw(v, 1)]
	var st_ank := [_p(v, v.rig.b_foot[0]), _p(v, v.rig.b_foot[1])]
	var st_guard := fist(v, off).distance_to(jaw(v))
	var r := { st_hip = st_hip, st_guard = st_guard }
	a.strike = id
	a.level = &"body" if body else &"head"
	a.strike_time_scale = 1.0
	# Fully out when it hits nothing (inside the active phase).
	var t_c := StrikeContact.contact_time(def, 1.0)
	var t_end := float(def.startup) + float(def.active) + float(def.recovery)
	var t := 0.0
	var guard_max := 0.0
	var low := INF
	var dip := 0.0
	var chamber := -INF
	var contact_done := false
	while t < t_end + 0.25:
		t += DT
		a.strike = id if t < t_end else &""
		a.strike_time = t
		v.update_visual(DT, 0.0, 0.0, a)
		if t <= t_end:
			guard_max = maxf(guard_max, fist(v, off).distance_to(jaw(v)))
		var lb := TC.lowest_bone(v)
		if lb < low:
			low = lb
			r.low_at = "%s t=%.2f" % [_lowest_name(v), t]
		if t < t_c:
			dip = minf(dip, _p(v, v.rig.b_pelvis).y - st_pel.y)
			if def.kind == &"kick":
				chamber = maxf(chamber, _p(v, v.rig.b_calf[side]).y)
		if not contact_done and t >= t_c - 1e-6:
			contact_done = true
			r.hip = hip_yaw(v) - st_hip
			r.shoulder = shoulder_yaw(v) - st_sh
			r.foot = [wrapf(foot_yaw(v, 0) - st_foot[0], -180, 180), wrapf(foot_yaw(v, 1) - st_foot[1], -180, 180)]
			r.heel = [_p(v, v.rig.b_foot[0]).y - st_ank[0].y, _p(v, v.rig.b_foot[1]).y - st_ank[1].y]
			var tv := torso_vec(v)
			r.lean_fwd = rad_to_deg(atan2(tv.z, tv.y))
			r.lean_side = rad_to_deg(atan2(tv.x, tv.y))
			r.elbow_y = _p(v, v.rig.b_lower[side]).y
			r.fist_y = fist(v, side).y
			r.shoulder_y = _p(v, v.rig.b_upper[side]).y
			r.off_fist_y = fist(v, off).y
			r.off_jaw = fist(v, off).distance_to(jaw(v))
			r.arm_fist_y = fist(v, side).y
			r.off_shoulder_y = _p(v, v.rig.b_upper[off]).y
			r.chin = jaw(v)
			r.sh_lead = _p(v, v.rig.b_upper[0])
			r.sh_rear = _p(v, v.rig.b_upper[1])
			r.knee_y = _p(v, v.rig.b_calf[side]).y
			r.hip_y = _p(v, v.rig.b_thigh[side]).y
			r.ankle = _p(v, v.rig.b_foot[side])
			r.knee = _p(v, v.rig.b_calf[side])
	r.guard_max = guard_max
	r.low = low
	r.dip = dip
	r.chamber = chamber
	a.strike = &""
	_settle(v, a, 30)
	return r


func test_punch_mechanics() -> void:
	for arch in ARCHS:
		var v := _make(arch)
		for id in PUNCHES:
			var m := measure(v, id)
			var heel_r: float = m.heel[1]
			print("  %s %-9s hips %+5.0f deg shoulders %+5.0f deg  rear foot %+4.0f deg heel %+.3f  lead foot %+4.0f heel %+.3f  off-hand->jaw contact %.3f max %.3f (stance %.3f)  elbow-fist dy %+.3f  dip %+.3f  lean fwd %+3.0f side %+3.0f  low %.3f %s" % [
					arch, id, m.hip, m.shoulder, m.foot[1], heel_r, m.foot[0], m.heel[0], m.off_jaw, m.guard_max, m.st_guard,
					float(m.elbow_y) - float(m.fist_y), m.dip, m.lean_fwd, m.lean_side, m.low, m.get("low_at", "")])
			# The guard hand is at the jaw at contact and never drifts away from it.
			assert_lt(m.off_jaw, 0.2, "%s %s: guard hand at the jaw at contact (%.3f m)" % [arch, id, m.off_jaw])
			assert_lt(float(m.guard_max) - float(m.st_guard), 0.03, "%s %s: guard hand drifts away (%.3f m)" % [arch, id, float(m.guard_max) - float(m.st_guard)])
			assert_gt(m.low, -0.01, "%s %s: limb below the mat (%.3f)" % [arch, id, m.low])
			match id:
				&"jab":
					# Lead shoulder turns in (hips and shoulders turn to the right).
					assert_lt(m.shoulder, -8.0, "%s jab: shoulders turn into the jab (%.0f deg)" % [arch, m.shoulder])
				&"cross", &"rear_hook":
					assert_gt(m.hip, 30.0, "%s %s: hips rotate through (%.0f deg)" % [arch, id, m.hip])
					assert_gt(m.shoulder, 40.0, "%s %s: shoulders rotate through (%.0f deg)" % [arch, id, m.shoulder])
					# Rear heel up and the rear foot pivots (toes turn in = to the left).
					assert_gt(heel_r, 0.025, "%s %s: rear heel lifts (%.3f m)" % [arch, id, heel_r])
					assert_gt(m.foot[1], 15.0, "%s %s: rear foot pivots (%.0f deg)" % [arch, id, m.foot[1]])
				&"uppercut":
					assert_lt(m.dip, -0.04, "%s uppercut: knees dip first (%.3f m)" % [arch, m.dip])
					assert_gt(m.hip, 20.0, "%s uppercut: hips drive (%.0f deg)" % [arch, m.hip])
				&"lead_hook":
					# Lead heel up and out, toes pivot in (to the right) with the hips.
					assert_gt(float(m.heel[0]), 0.025, "%s lead hook: lead heel lifts (%.3f m)" % [arch, float(m.heel[0])])
					assert_lt(float(m.foot[0]), -15.0, "%s lead hook: lead foot pivots (%.0f deg)" % [arch, float(m.foot[0])])
					assert_lt(m.hip, -25.0, "%s lead hook: hips turn (%.0f deg)" % [arch, m.hip])
			if id == &"lead_hook" or id == &"rear_hook":
				# Horizontal hook: elbow up near fist height, not dropped below it.
				var dy: float = float(m.elbow_y) - float(m.fist_y)
				assert_gt(dy, -0.1, "%s %s: elbow up behind the fist (dy %.3f)" % [arch, id, dy])
		v.free()


func test_kick_mechanics() -> void:
	for arch in ARCHS:
		var v := _make(arch)
		for id in KICKS:
			var m := measure(v, id)
			var support_pivot: float = m.foot[0]
			var hand_drop: float = float(m.shoulder_y) - float(m.arm_fist_y)
			var shin := (m.ankle as Vector3) - (m.knee as Vector3)
			var shin_tilt := rad_to_deg(asin(clampf(shin.normalized().y, -1.0, 1.0)))
			print("  %s %-9s hips %+5.0f deg  support foot pivot %+4.0f deg  lean back %+3.0f side %+3.0f  rear fist %.2f below shoulder  lead glove->jaw %.3f  chamber knee %.2f m  shin tilt %+3.0f deg  low %.3f %s" % [
					arch, id, m.hip, support_pivot, -float(m.lean_fwd), m.lean_side, hand_drop, m.off_jaw, m.chamber, shin_tilt, m.low, m.get("low_at", "")])
			assert_gt(m.low, -0.01, "%s %s: limb below the mat (%.3f)" % [arch, id, m.low])
			# Support foot pivots outwards (toes turn to the left, heel to the target).
			assert_gt(support_pivot, 60.0, "%s %s: support foot pivots (%.0f deg)" % [arch, id, support_pivot])
			# Hips turn over (to the left) through the kick.
			assert_gt(m.hip, 60.0, "%s %s: hips turn over (%.0f deg)" % [arch, id, m.hip])
			# Kicking-side arm swings down for counter-balance.
			assert_gt(hand_drop, 0.15, "%s %s: rear arm swings down (%.2f m)" % [arch, id, hand_drop])
			assert_lt(m.off_jaw, 0.22, "%s %s: lead glove covers the chin (%.3f m)" % [arch, id, m.off_jaw])
			if id == &"head_kick":
				assert_gt(-float(m.lean_fwd), 10.0, "%s head kick: torso leans back (%.0f deg)" % [arch, -float(m.lean_fwd)])
		v.free()


func test_straight_punches_keep_chin_tucked() -> void:
	for arch in ARCHS:
		var v := _make(arch)
		for id: StringName in [&"jab", &"cross"]:
			var m := measure(v, id)
			# Chin tucked behind the punching shoulder: that shoulder rolls up towards the chin.
			var chin: Vector3 = m.chin
			var sh: Vector3 = m.sh_lead if id == &"jab" else m.sh_rear
			print("  %s %-6s chin %.3f m above the punching shoulder" % [arch, id, chin.y - sh.y])
			assert_lt(chin.y - sh.y, 0.11, "%s %s: chin stays down (%.3f m above the punching shoulder)" % [arch, id, chin.y - sh.y])
		v.free()


static func _lowest_name(v: FighterVisual) -> String:
	var sk := v.skeleton
	var best := ""
	var low := INF
	for b in sk.get_bone_count():
		var y := (v.model.transform * TC.pose_global(sk, b).origin).y
		if y < low:
			low = y
			best = sk.get_bone_name(b)
	return best
