extends TestCase
## Hand-authored hit reactions (HitReactions, through the proposed FighterAnimator hook in
## HitReactionPreview) and the body-shot stun (DamageSystem). Every visual test prints its
## measured numbers, old animator vs new, so the same file documents before / after.

const TC := preload("res://tests/test_character.gd")
const PREVIEW := preload("res://scripts/animation/hit_reaction_preview.gd")
const DT := 1.0 / 60.0


# -----------------------------------------------------------------------------
# Simulation: body-shot stun
# -----------------------------------------------------------------------------

func _state(id: StringName = &"striker") -> FighterCombatState:
	return FighterCombatState.new(FighterAttributes.ARCHETYPES[id].attributes)


func _step_for(s: FighterCombatState, h: HealthZones, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		DamageSystem.step(s, DT, h)


## One clean standing body hit (health kept high so only the stun can trigger).
func _body_hit(s: FighterCombatState, h: HealthZones, strike: StringName, dmg: float, counter: bool,
		side: float) -> StringName:
	h.body = 100.0
	var before := h.body
	h.body -= dmg
	s.last_hit_side = side
	s.set_hit_detail(strike, counter, -1)
	return DamageSystem.on_clean_hit(s, h, &"body", -1, dmg, counter, before, false, strike)


func _sequence(strike: StringName, dmg: float, n: int, gap: float, side := 0.6) -> Array[StringName]:
	var s := _state()
	var h := HealthZones.new()
	var out: Array[StringName] = []
	for i in n:
		s.stamina = 100.0 - float(i % 40)
		out.append(_body_hit(s, h, strike, dmg, false, side))
		_step_for(s, h, gap)
	return out


func test_stun_is_deterministic_and_scales_with_the_shot() -> void:
	var a := _sequence(&"body_kick", 12.0, 200, 3.8)
	var b := _sequence(&"body_kick", 12.0, 200, 3.8)
	assert_eq(a, b, "same hits, same stuns")
	var kicks := a.count(&"stunned")
	var jabs := _sequence(&"jab", 3.6, 200, 3.8).count(&"stunned")
	var hooks := _sequence(&"rear_hook", 10.0, 200, 3.8).count(&"stunned")
	print("  stuns per 200 clean body hits (cooldown always over): body kick %d, rear hook %d, jab %d" % [kicks, hooks, jabs])
	print("  chance: body kick %.2f, counter body kick %.2f, rear hook %.2f, jab %.2f" % [
		DamageSystem.stun_chance(_state(), &"body_kick", 12.0, false),
		DamageSystem.stun_chance(_state(), &"body_kick", 12.0, true),
		DamageSystem.stun_chance(_state(), &"rear_hook", 10.0, false),
		DamageSystem.stun_chance(_state(), &"jab", 3.6, false)])
	assert_gt(kicks, 30, "clean body kicks stun now and then")
	assert_lt(kicks, 120, "but not every time")
	assert_gt(kicks, hooks, "kicks stun more than punches")
	assert_gt(hooks, jabs, "hooks stun more than jabs")
	var sw := _state(&"wrestler")
	assert_lt(DamageSystem.stun_chance(sw, &"body_kick", 12.0, false),
			DamageSystem.stun_chance(_state(&"striker"), &"body_kick", 12.0, false) + 1e-6,
			"a tougher body (wrestler) is not easier to stun")
	var tired := _state()
	tired.stamina = 20.0
	assert_gt(DamageSystem.stun_chance(tired, &"body_kick", 12.0, false),
			DamageSystem.stun_chance(_state(), &"body_kick", 12.0, false), "fatigue makes it easier")


func test_stun_effects_and_cooldown_prevent_stun_lock() -> void:
	# Kicks every 0.25 s for 40 s: no stun may start within the cooldown after the last ended.
	var s := _state()
	var h := HealthZones.new()
	var starts := PackedFloat32Array()
	var stunned_time := 0.0
	var t := 0.0
	var ends := -INF
	var was := false
	for i in 160:
		s.stamina = 30.0
		var r := _body_hit(s, h, &"body_kick", 14.0, true, 0.6)
		if r == &"stunned":
			starts.append(t)
			assert_gt(t - ends, DamageSystem.STUN_COOLDOWN - 1e-3, "stun %.2f s after the last one ended" % (t - ends))
			assert_true(DamageSystem.incapacitated(s), "stunned: cannot strike or block")
			assert_close(DamageSystem.move_factor(s, h), DamageSystem.STUN_MOVE_MUL, 3, "stunned: slowed")
			assert_true(s.stun >= DamageSystem.STUN_TIME_MIN - 1e-6 and s.stun <= DamageSystem.STUN_TIME_MAX + 1e-6,
					"stun length %.2f s" % s.stun)
		for k in 15:
			DamageSystem.step(s, DT, h)
			if s.stun > 0.0:
				stunned_time += DT
				was = true
			elif was:
				was = false
				ends = t + (k + 1) * DT
		t += 0.25
	var share := stunned_time / t
	print("  constant counter body kicks for %.0f s: %d stuns, stunned %.0f %% of the time" % [t, starts.size(), share * 100.0])
	assert_gt(starts.size(), 2, "the pressure does stun")
	assert_lt(share, 0.2, "no stun-lock")


func test_liver_tier_and_where_stun_never_happens() -> void:
	var liver := 0
	var stuns := 0
	for i in 300:
		var s := _state()
		var h := HealthZones.new()
		s.stun_rolls = i
		s.stamina = float(i % 100)
		var r := _body_hit(s, h, &"lead_hook", 11.0, true, -0.7)
		if r == &"body_hurt":
			liver += 1
			assert_true(s.last_hit_liver, "liver shot flagged for the animation")
			assert_gt(s.body_hurt, 0.0)
		elif r == &"stunned":
			stuns += 1
	var other := 0
	for i in 300:
		var s := _state()
		var h := HealthZones.new()
		s.stun_rolls = i
		if _body_hit(s, h, &"rear_hook", 11.0, false, 0.7) == &"body_hurt":
			other += 1
	print("  300 counter lead hooks to the liver: %d liver shots, %d stuns; rear hooks to the left side: %d liver shots" % [liver, stuns, other])
	assert_gt(liver, 5, "counter hooks to the liver side can fold the fighter")
	assert_eq(other, 0, "no liver shot from the other side without a counter")
	# Grounded hits, grapple strikes (no strike id) and head / leg hits never stun.
	for i in 100:
		var s := _state()
		var h := HealthZones.new()
		s.stun_rolls = i
		h.body = 90.0
		assert_ne(DamageSystem.on_clean_hit(s, h, &"body", -1, 14.0, true, 100.0, true, &"body_kick"), &"stunned")
		assert_ne(DamageSystem.on_clean_hit(s, h, &"body", -1, 14.0, true, 100.0, false, &""), &"stunned")
		assert_ne(DamageSystem.on_clean_hit(s, h, &"head", -1, 14.0, true, 100.0, false, &"head_kick"), &"stunned")
	DamageSystem.stun_enabled = false
	var off := _sequence(&"body_kick", 14.0, 100, 3.8).count(&"stunned")
	DamageSystem.stun_enabled = true
	assert_eq(off, 0, "switch off works")


class Fight:
	var a: TestCombatant
	var b: TestCombatant
	var sys := CombatSystem.new()


func _fight() -> Array[String]:
	var f := Fight.new()
	f.a = TestCombatant.new(&"striker")
	f.b = TestCombatant.new(&"wrestler")
	f.a.movement.reset(0, 0, 0)
	f.b.movement.reset(0, 1.15, PI)
	f.sys.reset(f.a, f.b, 3)
	var log: Array[String] = []
	for i in 60 * 40:
		if i % 60 == 0:
			f.b.health.body = 100.0
			f.a.combat.stamina = 100.0
			f.a.commands.strike = &"body_kick"
		if i % 60 == 25:
			f.b.commands.strike = &"jab"  # sometimes a counter
		f.a.movement.reset(0, 0, 0)
		f.b.movement.reset(0, 1.15, PI)
		f.sys.pre_step(DT, f.a, f.b)
		f.sys.post_step(DT, f.a, f.b)
		f.a.commands.strike = &""
		f.b.commands.strike = &""
		for e in f.sys.events:
			if e.type != &"hit" and e.type != &"blocked":
				log.append("%d %s %s" % [i, e.type, e.strike])
				if e.type == &"stunned":
					assert_eq(f.b.combat.strike, &"", "the stunned fighter's strike is lost")
					assert_true(f.b.combat.busy(), "stunned counts as busy")
	return log


func test_stun_in_the_combat_system() -> void:
	var a := _fight()
	var b := _fight()
	assert_eq(a, b, "same fight, same stuns")
	var n := 0
	for l in a:
		if l.contains("stunned"):
			n += 1
	print("  40 body kicks in a CombatSystem fight: %d stunned events (%s)" % [n, ", ".join(a.slice(0, 6))])
	assert_gt(n, 0, "the event reaches the event list")


# -----------------------------------------------------------------------------
# Visual: reactions through the proposed hook
# -----------------------------------------------------------------------------

func _make(new_reactions: bool) -> FighterVisual:
	var v := FighterVisual.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(v)
	v.setup(FighterAttributes.ARCHETYPES[&"striker"])
	v.animator.idle_enabled = false
	PREVIEW.use(v, new_reactions)
	return v


func _settle(v: FighterVisual, a: CombatAnimState, frames := 40) -> void:
	for k in frames:
		v.update_visual(DT, 0.0, 0.0, a)


static func _hit(a: CombatAnimState, zone: StringName, strike: StringName, strength: float, side: float,
		counter := false, blocked := false, liver := false, leg := -1) -> void:
	a.hit_zone = zone
	a.hit_age = 0.0
	a.hit_strike = strike
	a.hit_strength = strength
	a.hit_side = side
	a.hit_counter = counter
	a.hit_blocked = blocked
	a.hit_liver = liver
	a.hit_leg = leg
	a.hitstun = float(StrikeData.STRIKES[strike].hitstun) if StrikeData.STRIKES.has(strike) else 0.25


## Head direction (model space): x = yaw (+ = to the fighter's left), y = pitch (+ = chin up), deg.
static func _head_dir(v: FighterVisual) -> Vector2:
	var f := v.rig.head_basis * Vector3(0, 0, 1)
	return Vector2(rad_to_deg(atan2(f.x, f.z)), rad_to_deg(asin(clampf(f.y, -1.0, 1.0))))


## Chest forward tilt (deg, + = folded forward) and roll (deg, + = left side up).
static func _chest(v: FighterVisual) -> Vector2:
	var b := v.rig.chest_xf.basis
	var up := b * Vector3.UP
	var left := b * Vector3(1, 0, 0)
	var fwd := b * Vector3(0, 0, 1)
	# Total tilt from vertical, signed: + towards the chest's own front (fold), - backwards.
	var tilt := rad_to_deg(acos(clampf(up.y, -1.0, 1.0)))
	var sgn := 1.0 if Vector2(up.x, up.z).dot(Vector2(fwd.x, fwd.z)) >= 0.0 else -1.0
	return Vector2(tilt * sgn, rad_to_deg(asin(clampf(left.y, -1.0, 1.0))))


class Trace:
	var yaw := 0.0      # peak signed head yaw change (largest magnitude)
	var pitch := 0.0    # peak head pitch-up change
	var fold := 0.0     # peak chest fold change (forward)
	var back := 0.0     # peak chest lean back (deg, positive)
	var roll := 0.0     # chest roll change at the fold peak
	var drop := 0.0     # peak pelvis drop
	var hand_drop := Vector2.ZERO  # peak hand drop (left, right)
	var t_half := -1.0  # first time the chest fold reaches half its peak
	var step := 0.0     # largest per-frame joint step
	var step_at := ""   # where it happened (frame time, joint)
	var slide := 0.0    # largest horizontal planted-foot displacement
	var end_err := 0.0  # largest joint distance from the settled pose at the end


## Runs one reaction for `seconds` and measures it against the settled pose before it.
func _trace(v: FighterVisual, a: CombatAnimState, seconds: float, each := Callable()) -> Trace:
	_settle(v, a)
	var tr := Trace.new()
	var h0 := _head_dir(v)
	var c0 := _chest(v)
	var p0 := v.rig.pelvis_pos.y
	var hand0: Array[float] = [TC.effector_local(v, &"hand_l").y, TC.effector_local(v, &"hand_r").y]
	var rest := TC.joints(v)
	var prev := TC.joints(v)
	var feet0: Array[Vector3] = [rest[8], rest[9]]
	var folds := PackedFloat32Array()
	var zone := a.hit_zone
	var frames := int(seconds / DT)
	for k in frames:
		if each.is_valid():
			each.call(a, k)
		v.update_visual(DT, 0.0, 0.0, a)
		if a.hit_zone != &"":
			a.hit_age += DT
			if a.hit_age >= FighterCombatState.HIT_MEMORY:
				a.hit_zone = &""
		a.hitstun = maxf(0.0, a.hitstun - DT)
		var before := prev.duplicate()
		var st := TC.max_step(v, prev)
		if st > tr.step:
			tr.step = st
			var ji := 0
			for q in prev.size():
				if prev[q].distance_to(before[q]) >= st - 1e-6:
					ji = q
			tr.step_at = "%.2fs j%d" % [(k + 1) * DT, ji]
		var hd := _head_dir(v) - h0
		if absf(hd.x) > absf(tr.yaw):
			tr.yaw = hd.x
		tr.pitch = maxf(tr.pitch, hd.y)
		var c := _chest(v) - c0
		folds.append(c.x)
		tr.back = maxf(tr.back, -c.x)
		if c.x > tr.fold:
			tr.fold = c.x
			tr.roll = c.y
		tr.drop = maxf(tr.drop, p0 - v.rig.pelvis_pos.y)
		tr.hand_drop.x = maxf(tr.hand_drop.x, hand0[0] - TC.effector_local(v, &"hand_l").y)
		tr.hand_drop.y = maxf(tr.hand_drop.y, hand0[1] - TC.effector_local(v, &"hand_r").y)
		var j := TC.joints(v)
		for s in 2:
			var f := j[8 + s]
			if f.y < feet0[s].y + 0.003:
				tr.slide = maxf(tr.slide, Vector2(f.x - feet0[s].x, f.z - feet0[s].z).length())
	for k in folds.size():
		if folds[k] >= tr.fold * 0.5:
			tr.t_half = (k + 1) * DT
			break
	var end := TC.joints(v)
	tr.end_err = TC.max_dist(rest, end)
	a.hit_zone = zone
	return tr


## Every head strike reacts in its own direction; counters are bigger.
func test_head_reaction_direction_per_strike() -> void:
	var lines := PackedStringArray()
	var res := {}
	for new_r: bool in [false, true]:
		for case: Array in [[&"jab", 0.2, 0.05, false], [&"cross", 0.4, 0.1, false], [&"lead_hook", 0.5, -0.8, false],
				[&"rear_hook", 0.6, 0.8, false], [&"uppercut", 0.55, -0.05, false], [&"jab", 0.25, 0.05, true],
				[&"head_kick", 1.0, 0.9, false]]:
			var v := _make(new_r)
			var a := CombatAnimState.new()
			_settle(v, a)
			_hit(a, &"head", case[0], case[1], case[2], case[3])
			var tr := _trace(v, a, 1.1)
			var key := "%s%s" % [case[0], "_counter" if case[3] else ""]
			if new_r:
				res[key] = tr
			lines.append("  %-3s %-15s head yaw %+6.1f deg  chin up %+5.1f deg  chest fold %+5.1f back %4.1f deg  max step %.4f m  feet %.4f m  end %.4f m" % [
				"new" if new_r else "old", key, tr.yaw, tr.pitch, tr.fold, tr.back, tr.step, tr.slide, tr.end_err])
			v.free()
	print("\n".join(lines))
	var jab: Trace = res["jab"]
	var cross: Trace = res["cross"]
	var lh: Trace = res["lead_hook"]
	var rh: Trace = res["rear_hook"]
	var up: Trace = res["uppercut"]
	var jc: Trace = res["jab_counter"]
	assert_gt(jab.pitch, 6.0, "jab snaps the head back")
	assert_lt(absf(jab.yaw), jab.pitch * 0.5, "jab: straight back, little turn")
	assert_gt(cross.pitch, jab.pitch * 1.2, "the cross snaps harder than the jab")
	assert_gt(lh.yaw, 15.0, "lead hook (from his right) turns the head to his left")
	assert_lt(rh.yaw, -15.0, "rear hook (from his left) turns the head to his right")
	assert_gt(up.pitch, cross.pitch, "the uppercut lifts the chin most")
	assert_gt(up.back, 3.0, "the uppercut rocks the torso back")
	assert_gt(jc.pitch, jab.pitch * 1.25, "a counter jab is bigger")
	for k: String in res:
		var tr: Trace = res[k]
		assert_lt(tr.step, 0.07, "%s: no pop (%.3f m/frame)" % [k, tr.step])
		assert_lt(tr.slide, 0.005, "%s: planted feet stay (%.4f m)" % [k, tr.slide])
		assert_lt(tr.end_err, 0.01, "%s: settles back into the stance (%.4f m)" % [k, tr.end_err])


## Body shots visibly hurt: fold towards the hit, delayed pain for kicks and the liver.
func test_body_pain_is_visible_and_delayed() -> void:
	var lines := PackedStringArray()
	var res := {}
	for new_r: bool in [false, true]:
		for case: Array in [[&"jab", 0.2, 0.1, false], [&"lead_hook", 0.5, -0.8, false], [&"rear_hook", 0.55, 0.8, false],
				[&"body_kick", 0.65, 0.7, false], [&"lead_hook", 0.55, -0.8, true]]:
			var v := _make(new_r)
			var a := CombatAnimState.new()
			_settle(v, a)
			_hit(a, &"body", case[0], case[1], case[2], false, false, case[3])
			var tr := _trace(v, a, 1.1)
			var key := "%s%s" % [case[0], "_liver" if case[3] else ""]
			if new_r:
				res[key] = tr
			lines.append("  %-3s %-15s chest fold %+5.1f deg (half at %.2f s)  roll %+5.1f deg  hips drop %.3f m  hands drop L %.3f R %.3f m  step %.4f (%s)  feet %.4f  end %.4f" % [
				"new" if new_r else "old", key, tr.fold, tr.t_half, tr.roll, tr.drop, tr.hand_drop.x, tr.hand_drop.y,
				tr.step, tr.step_at, tr.slide, tr.end_err])
			v.free()
	print("\n".join(lines))
	var kick: Trace = res["body_kick"]
	var liver: Trace = res["lead_hook_liver"]
	var lh: Trace = res["lead_hook"]
	var rh: Trace = res["rear_hook"]
	assert_gt(kick.fold, 20.0, "a body kick folds the torso")
	assert_gt(kick.drop, 0.04, "the knees dip")
	assert_gt(kick.hand_drop.x, 0.15, "the left hand comes down to clutch the kicked (left) side")
	assert_gt(kick.t_half, 0.15, "the pain arrives late (%.2f s)" % kick.t_half)
	assert_gt(liver.t_half, kick.t_half - 1e-3, "the liver shot is at least as delayed")
	assert_gt(liver.hand_drop.y, 0.15, "the right hand clutches the liver")
	assert_gt(lh.roll, 1.0, "a lead hook to the body (his right side) crunches him over his right side (left side up)")
	assert_lt(rh.roll, -1.0, "a rear hook (his left side) crunches him over his left side")
	assert_gt(lh.hand_drop.y, 0.06, "the right elbow drops to cover")
	for k: String in res:
		var tr: Trace = res[k]
		assert_lt(tr.step, 0.07, "%s: no pop (%.3f m/frame)" % [k, tr.step])
		assert_lt(tr.slide, 0.005, "%s: planted feet stay (%.4f m)" % [k, tr.slide])
		assert_lt(tr.end_err, 0.01, "%s: settles back (%.4f m)" % [k, tr.end_err])


## Body hurt (doubled over), stun, leg kicks and blocked shots: shape, no pops, feet planted.
func test_sustained_states_legs_and_blocks() -> void:
	var lines := PackedStringArray()
	var res := {}
	for new_r: bool in [false, true]:
		for name: String in ["body_hurt_liver", "stun", "leg_outside", "leg_inside_rear", "leg_hurt_leg",
				"blocked_cross", "blocked_hook", "blocked_body_kick", "hook_alone", "combo_jab_cross_hook"]:
			var v := _make(new_r)
			var a := CombatAnimState.new()
			_settle(v, a)
			var each := Callable()
			match name:
				"body_hurt_liver":
					_hit(a, &"body", &"lead_hook", 0.55, -0.8, true, false, true)
					each = func(s: CombatAnimState, k: int) -> void:
						s.body_hurt = clampf((54 - k) * DT / 0.3, 0.0, 1.0)
				"stun":
					_hit(a, &"body", &"body_kick", 0.6, 0.7)
					each = func(s: CombatAnimState, k: int) -> void:
						var left := 0.5 - k * DT
						s.stun = clampf(left / 0.12, 0.0, 1.0)
						s.stun_time = k * DT if left > 0.0 else 0.0
				"leg_outside":
					_hit(a, &"legs", &"leg_kick", 0.4, 0.7, false, false, false, 0)
				"leg_inside_rear":
					_hit(a, &"legs", &"leg_kick", 0.4, 0.7, false, false, false, 1)
				"leg_hurt_leg":
					a.limp = 0.8
					_settle(v, a)
					_hit(a, &"legs", &"leg_kick", 0.45, 0.7, false, false, false, 0)
				"blocked_cross":
					_hit(a, &"head", &"cross", 0.2, 0.05, false, true)
				"blocked_hook":
					_hit(a, &"head", &"lead_hook", 0.25, -0.8, false, true)
				"blocked_body_kick":
					_hit(a, &"body", &"body_kick", 0.35, 0.7, false, true)
				"hook_alone":
					_hit(a, &"head", &"lead_hook", 0.5, -0.8)
				"combo_jab_cross_hook":
					_hit(a, &"head", &"jab", 0.2, 0.05)
					each = func(s: CombatAnimState, k: int) -> void:
						if k == 14:
							_hit(s, &"head", &"cross", 0.4, 0.1)
						elif k == 30:
							_hit(s, &"head", &"lead_hook", 0.5, -0.8)
			var tr := _trace(v, a, 2.4 if name == "body_hurt_liver" else 1.6, each)
			if new_r:
				res[name] = tr
			lines.append("  %-3s %-20s fold %+5.1f  roll %+5.1f  yaw %+5.1f  hips drop %.3f  hands drop L %.3f R %.3f  step %.4f (%s)  feet %.4f  end %.4f" % [
				"new" if new_r else "old", name, tr.fold, tr.roll, tr.yaw, tr.drop, tr.hand_drop.x, tr.hand_drop.y,
				tr.step, tr.step_at, tr.slide, tr.end_err])
			v.free()
	print("\n".join(lines))
	var bh: Trace = res["body_hurt_liver"]
	assert_gt(bh.fold, 35.0, "doubled over")
	assert_gt(bh.hand_drop.y, 0.2, "the right hand on the liver")
	var st: Trace = res["stun"]
	assert_gt(st.hand_drop.x, 0.08, "stunned: the guard drifts down")
	assert_gt(st.drop, 0.04, "stunned: sunk, heavy posture")
	var lo: Trace = res["leg_outside"]
	assert_gt(lo.drop, 0.03, "leg kick: the weight drops off the kicked leg")
	assert_gt(res["leg_hurt_leg"].drop, lo.drop, "a hurt leg buckles more")
	assert_lt(res["combo_jab_cross_hook"].step, res["hook_alone"].step + 0.01, "a combo re-trigger adds no pop")
	for k: String in res:
		var tr: Trace = res[k]
		var limit := 0.07
		assert_lt(tr.step, limit, "%s: no pop (%.3f m/frame)" % [k, tr.step])
		# A swept foot is lifted before it moves, so on the mat it stays put.
		assert_lt(tr.slide, 0.005, "%s: planted feet stay (%.4f m)" % [k, tr.slide])
		assert_lt(tr.end_err, 0.01, "%s: settles back (%.4f m)" % [k, tr.end_err])


func test_reactions_are_deterministic() -> void:
	var runs: Array[PackedVector3Array] = []
	for rep in 2:
		var v := _make(true)
		var a := CombatAnimState.new()
		_settle(v, a)
		var out := PackedVector3Array()
		for hit: Array in [[&"head", &"jab", 0.2, 0.05], [&"body", &"body_kick", 0.6, 0.7], [&"head", &"lead_hook", 0.5, -0.8],
				[&"legs", &"leg_kick", 0.4, 0.7]]:
			_hit(a, hit[0], hit[1], hit[2], hit[3])
			for k in 20:
				v.update_visual(DT, 0.0, 0.0, a)
				a.hit_age += DT
			out.append_array(TC.joints(v))
		runs.append(out)
		v.free()
	assert_lt(TC.max_dist(runs[0], runs[1]), 1e-5, "same hits, same reactions")
