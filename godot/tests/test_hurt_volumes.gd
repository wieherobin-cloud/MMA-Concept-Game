extends TestCase
## Body-shaped hurt volumes (HurtVolumes <- HurtProxy <- HurtPoseBank) against the RENDERED
## skeleton: real Fighter nodes run the scripted sequences of tools/hitbox/hurt_scenarios.gd
## (stance, footwork, every strike at head and body level, blocks, hit reactions, rocked,
## body hurt, shoot / sprawl) and every damage volume (head, neck, chest, abdomen, thighs,
## shins) must stay within the per-state p95 limits below (axis Hausdorff distance, cm).
##
## A failure after an animation change usually means the bank is stale: re-bake it with
##   Godot_v4.8-stable_win64_console.exe --headless --path . --script res://tools/hitbox/hurt_bake.gd
## and look at the full table with tools/hitbox/hurt_measure.gd (-- --noidle).
##
## The limits cover the states in which the simulation tests strikes against volumes (both
## fighters standing, no grapple). Residuals that stay: the render-only gait phase (walk legs),
## the rocked wobble and stumble (FighterAnimator._damage runs them on render time: the hips
## lurch up to ~17 cm, so "rocked" and strikes thrown while rocked, "rocked_strike", get
## their own wider limits until that phase comes from simulation time),
## render history the simulation does not keep: the carry-over of a reaction interrupted by the
## next hit, and the heavy-hit stagger clip under a following strike.
## The reaction variant itself is sim-side (hit_seq) and baked per variant. The walk
## numbers vary by ~1-3 cm between runs (the rendered gait is not bit-reproducible).
## Shoot / stuffed: keyed by normalised action time (GrapplePoses u = time / length) plus the
## sprawl's flattened key (HurtProxy.flatten_w); stuffed only occurs in the clinch sequence.

const PAIRS: Array = [[&"striker", &"wrestler"], [&"wrestler", &"bjj"], [&"bjj", &"striker"]]
const SEQS: Array[StringName] = [&"stand", &"strikes", &"damage", &"grapple"]
## Damage volumes (HurtStats.VOLS indices): 0..3 upper body, 4..7 legs.
const UPPER := [0, 1, 2, 3]
const LEGS := [4, 5, 6, 7]
## category prefix -> [upper p95 limit, legs p95 limit] (cm). First matching prefix wins;
## "(active)" = active phase of a strike only.
const LIMITS := [
	["stance", 4.5, 7.0],
	["block", 10.0, 11.0],
	["walk", 13.0, 34.0],
	["hit_", 11.5, 17.0],
	["body_hurt", 13.5, 14.0],
	["rocked_strike", 22.0, 22.0],
	["rocked", 15.0, 16.0],
	["strike_ (active)", 10.0, 18.0],
	["strike_", 14.0, 37.0],
	["act_sprawl", 8.0, 17.0],
	["act_shoot", 12.0, 12.0],
]
## Legacy volumes before this change (p95, cm, same sequences, idle on): stance head 26.8,
## walk head 28.9 / legs 47-52, block 34.8, strikes active head 21-58, kicks legs 92-140.


static var _stats: HurtStats


func _measure() -> HurtStats:
	if _stats != null:
		return _stats
	var stats := HurtStats.new()
	var ref := HurtBodyRef.new()
	var refp := PackedVector3Array()
	var cur := HurtVolumes.new()
	var root := (Engine.get_main_loop() as SceneTree).root
	for pair: Array in PAIRS:
		for sq in SEQS:
			var sc := HurtScenarios.new()
			sc.start(root, pair[0], pair[1], sq, false)
			ref.setup(sc.red.visual)
			while not sc.done():
				sc.step()
				for f: Fighter in [sc.red, sc.blue]:
					ref.measure(f.visual, f.transform, refp)
					cur.update_combatant(f, sc.blue if f == sc.red else sc.red)
					stats.add(HurtStats.group_of(HurtScenarios.category(f, sc.combat.grapple)), refp, null, cur)
			sc.finish()
	_stats = stats
	return stats


static func _limit(cat: String) -> Array:
	for l: Array in LIMITS:
		var pre: String = l[0]
		if pre.ends_with(" (active)"):
			if cat.begins_with(pre.trim_suffix(" (active)")) and cat.ends_with(" (active)"):
				return l
		elif cat.begins_with(pre):
			return l
	return []


func test_bank_is_baked_for_this_layout() -> void:
	var b := HurtProxy.bank()
	assert_eq(b.count.size(), HurtProxy.ARCH_IDS.size() * HurtProxy.TRACKS,
			"hurt pose bank missing or stale: re-run tools/hitbox/hurt_bake.gd")
	assert_eq(b.fit.size() * HurtProxy.COUNT * 3, b.pts.size())
	assert_eq(HurtProxy.HIT_STRIKES, StrikeData.STRIKE_IDS.size(), "HurtProxy.HIT_STRIKES")


func test_volumes_follow_the_rendered_body() -> void:
	var stats := _measure()
	var checked := 0
	for cat: String in stats.cats:
		var l := _limit(cat)
		if l.is_empty():
			continue
		var d: Dictionary = stats.cats[cat]
		if d.n < 20:
			continue
		checked += 1
		for group in 2:
			var lim: float = l[1 + group]
			for v: int in (UPPER if group == 0 else LEGS):
				var e := 100.0 * HurtStats._p(d.cur[v], 0.95)
				assert_lt(e, lim, "%s %s p95 %.1f cm (limit %.0f; re-bake with tools/hitbox/hurt_bake.gd?)"
						% [cat, HurtStats.VOLS[v], e, lim])
	assert_gt(checked, 20, "states measured")


func test_stance_is_tight_for_every_archetype() -> void:
	# The plain stance is the state most strikes land in: upper body within 4.5 cm, legs 7 cm
	# (the rear leg settles after footwork through the render-only foot planting).
	var d: Dictionary = _measure().cats.get("stance", {})
	if not assert_true(not d.is_empty()):
		return
	for v in 8:
		assert_lt(100.0 * HurtStats._p(d.cur[v], 0.95), 4.5 if v < 4 else 7.0, HurtStats.VOLS[v])


func test_proxy_is_deterministic_and_sim_only() -> void:
	# Same simulation state -> identical volumes, without any Fighter / visual in the tree.
	var a := TestCombatant.new(&"wrestler")
	var b := TestCombatant.new(&"striker")
	a.height_scale = 0.97
	a.movement.reset(0.3, -0.2, 0.4)
	b.movement.reset(0.5, 0.8, PI)
	a.combat.guard = 0.6
	a.combat.strike = &"cross"
	a.combat.def = StrikeData.STRIKES[&"cross"]
	a.combat.elapsed = 0.2
	var v1 := HurtVolumes.new()
	var v2 := HurtVolumes.new()
	v1.update_combatant(a, b)
	v2.update_combatant(a, b)
	v2.update_combatant(a, b)
	for i in HurtProxy.COUNT:
		assert_eq(v1.p[i], v2.p[i], "point %d" % i)
	# Scaled with the height scale: the stance head of a taller fighter is higher.
	var s := TestCombatant.new(&"striker")
	var t := TestCombatant.new(&"striker")
	t.height_scale = 1.1
	v1.update_combatant(s)
	v2.update_combatant(t)
	assert_gt(v2.p[HurtProxy.P_HEAD_A].y, v1.p[HurtProxy.P_HEAD_A].y + 0.1)


func test_archetype_stances_differ() -> void:
	# The wrestler's crouched stance carries its head lower and further forward than the striker's.
	var s := TestCombatant.new(&"striker")
	var w := TestCombatant.new(&"wrestler")
	w.height_scale = 0.97
	var vs := HurtVolumes.new()
	var vw := HurtVolumes.new()
	vs.update_combatant(s)
	vw.update_combatant(w)
	assert_lt(vw.p[HurtProxy.P_HEAD_A].y, vs.p[HurtProxy.P_HEAD_A].y - 0.05)
	assert_gt(vw.p[HurtProxy.P_HEAD_A].z, vs.p[HurtProxy.P_HEAD_A].z + 0.03)


func test_legacy_toggle_reproduces_the_old_volumes() -> void:
	HurtVolumes.legacy = true
	var v := HurtVolumes.new()
	var c := TestCombatant.new(&"striker")
	c.movement.reset(0, 1, PI)
	v.update_combatant(c)
	HurtVolumes.legacy = false
	assert_true(v.legacy_shape)
	assert_true(v.head.is_equal_approx(Vector3(0, HitDetection.HEAD_Y, 1.0 - HitDetection.HEAD_Z)), str(v.head))


func test_close_range_curved_punches_land() -> void:
	# A head inside a hook's / uppercut's arc (0.6-0.8 m) is caught by the wrapping arm: a clean
	# head hit without a guard, a block with the guard up (tools/hitbox/hurt_close_range.gd).
	for did: StringName in [&"striker", &"wrestler", &"bjj"]:
		for sid: StringName in [&"lead_hook", &"rear_hook", &"uppercut"]:
			for d: float in [0.6, 0.7, 0.8]:
				assert_eq(HurtCloseRange.outcome(sid, did, d, false), "hh", "%s vs %s at %.1f m open" % [sid, did, d])
				assert_eq(HurtCloseRange.outcome(sid, did, d, true).left(1), "b", "%s vs %s at %.1f m guarded" % [sid, did, d])


func test_arm_test_only_for_curved_punches() -> void:
	var m := FighterMovement.new()
	m.reset(0.0, 0.0, 0.0)
	assert_false(HitDetection.arm_root(StrikeData.STRIKES[&"jab"], m, 1.0).is_finite())
	assert_false(HitDetection.arm_root(StrikeData.STRIKES[&"head_kick"], m, 1.0).is_finite())
	var s := HitDetection.arm_root(StrikeData.STRIKES[&"lead_hook"], m, 1.0)
	assert_true(s.is_finite())
	assert_gt(s.x, 0.0, "lead hand: the fighter's left (+X at yaw 0)")
	assert_lt(HitDetection.arm_root(StrikeData.STRIKES[&"rear_hook"], m, 1.0).x, 0.0)
	# Out of range the arm adds nothing: hooks still miss at 1.5 m.
	for did: StringName in [&"striker", &"wrestler", &"bjj"]:
		assert_eq(HurtCloseRange.outcome(&"lead_hook", did, 1.5, false), "-", "lead hook vs %s at 1.5 m" % did)


func test_face_down_ko_uses_its_own_track() -> void:
	# A head KO while doubled over / stunned falls face first (DownPoses V_FACE_KO).
	var s := FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes)
	s.down_state = &"falling"
	s.ko = true
	s.fall_kind = &"back"
	assert_eq(int(HurtProxy.select_track(s, null).x), HurtProxy.T_FALL + 3 + 1, "back KO")
	s.fall_kind = &"front"
	s.fall_side = 0.5
	assert_eq(int(HurtProxy.select_track(s, null).x), HurtProxy.T_FACE_KO + 1, "face-down KO fall")
	s.down_state = &"down"
	s.fall_side = -0.5
	assert_eq(int(HurtProxy.select_track(s, null).x), HurtProxy.T_FACE_KO + 2, "face-down KO lying")
	var b := HurtProxy.bank()
	for ai in HurtProxy.ARCH_IDS.size():
		for k in 4:
			assert_gt(b.count[ai * HurtProxy.TRACKS + HurtProxy.T_FACE_KO + k], 0, "face-down KO track %d baked" % k)


# --- light hits, strikes cut off, a second hit -----------------------------------------------

## Head of a standing striker after a clean cross of this strength, `age` seconds ago.
func _head_after(strength: float, age: float) -> Vector3:
	var c := TestCombatant.new(&"striker")
	c.combat.last_hit_zone = &"head"
	c.combat.last_hit_strike = &"cross"
	c.combat.last_hit_strength = strength
	c.combat.last_hit_age = age
	var v := HurtVolumes.new()
	v.update_combatant(c)
	return v.head


func test_a_light_hit_moves_the_volumes_as_far_as_the_body() -> void:
	# HitReactions: 0.7 + 0.7 x strength. In proportion to the strength alone the volumes of a
	# tired fighter's opponent stayed up to 24 cm behind the drawn head.
	var still := _head_after(0.0, 5.0)
	var light := _head_after(0.1, 0.1).distance_to(still)
	var full := _head_after(0.4, 0.1).distance_to(still)
	assert_gt(full, 0.05)
	assert_near(light / full, 0.77 / 0.98, 0.02)
	var hr := HitReactions.new()
	for zone in 3:
		var a := HurtProxy.HIT_AMP[zone]
		hr._str = 0.3
		assert_near(HurtProxy.hit_weight(zone, 0.5, 0.3), 0.5 * hr._amp(a.x, a.y) / (a.x + a.y * 0.5), 1e-4)


func test_a_strike_cut_off_fades_out() -> void:
	var c := TestCombatant.new(&"striker")
	var o := TestCombatant.new(&"wrestler")
	c.movement.reset(0.0, 0.0, 0.0)
	o.movement.reset(0.0, 1.1, PI)
	var still := HurtVolumes.new()
	still.update_combatant(c, o)
	StrikeSystem.start_strike(c.combat, &"body_kick", false)
	c.combat.elapsed = 0.3 * c.combat.time_scale
	var before := HurtVolumes.new()
	before.update_combatant(c, o)
	StrikeSystem.interrupt_strike(c.combat)
	var after := HurtVolumes.new()
	after.update_combatant(c, o)
	var ankle := HurtProxy.P_ANKLE_R
	var way := before.p[ankle].distance_to(still.p[ankle])
	assert_gt(way, 0.4, "the leg is up")
	assert_lt(after.p[ankle].distance_to(before.p[ankle]), 0.3 * way, "it does not drop in one step")
	c.combat.cut_age = 0.5
	after.update_combatant(c, o)
	assert_lt(after.p[ankle].distance_to(still.p[ankle]), 0.001, "half a second later he stands")


func test_a_second_hit_leaves_him_doubled_over_on_the_same_side() -> void:
	var c := TestCombatant.new(&"striker")
	var s := c.combat
	s.last_hit_zone = &"body"
	s.last_hit_strike = &"body_kick"
	s.last_hit_strength = 0.65
	s.last_hit_side = 0.6
	DamageSystem._double_up(s)
	s.body_hurt = DamageSystem.BODY_HURT_TIME - 0.7
	s.last_hit_age = 0.7
	var v := HurtVolumes.new()
	v.update_combatant(c)
	var head := v.head
	# A jab from the other side.
	s.last_hit_zone = &"head"
	s.last_hit_strike = &"jab"
	s.last_hit_strength = 0.2
	s.last_hit_side = -0.6
	s.last_hit_age = 0.0
	v.update_combatant(c)
	assert_lt(v.head.distance_to(head), 0.05)
