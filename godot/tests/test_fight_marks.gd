extends TestCase
## Marks of the fight (FightMarks): where a hit leaves its mark, how marks grow, fade and stay, and
## that they are render only.

const R := FightMarks.Region


func _region(strike: StringName, zone: StringName, side := 0.0, n := 0, height := 0.0, blocked := false, leg := -1) -> int:
	return FightMarks.region(blocked, strike, zone, side, leg, n, height)


func test_the_mark_is_on_the_side_the_strike_came_from() -> void:
	assert_eq(_region(&"rear_hook", &"head", 1.0), R.SIDE_L, "from his left")
	assert_eq(_region(&"lead_hook", &"head", -1.0), R.SIDE_R, "from his right")
	assert_eq(_region(&"body_kick", &"body", 1.0), R.RIBS_L)
	assert_eq(_region(&"lead_hook", &"body", -1.0, 0, 1.1), R.RIBS_R)
	assert_eq(_region(&"leg_kick", &"legs", 1.0, 0, 0.5, false, 0), R.THIGH_L)
	assert_eq(_region(&"leg_kick", &"legs", 1.0, 0, 0.5, false, 1), R.THIGH_R, "the leg that was hit, not the side")


func test_straight_strikes_mark_the_front() -> void:
	assert_eq(_region(&"jab", &"head", -0.3, 0), R.NOSE)
	assert_eq(_region(&"uppercut", &"head", 0.1, 0), R.MOUTH)
	assert_eq(_region(&"front_kick", &"body", 0.2, 0, 1.0), R.BELLY)
	assert_eq(_region(&"cross", &"body", 0.3, 0, 1.4), R.CHEST, "a head punch that lands low")


func test_blocked_hits_mark_the_forearms_only() -> void:
	for zone: StringName in [&"head", &"body"]:
		assert_eq(_region(&"cross", zone, 0.5, 0, 0.0, true), R.ARM_L)
		assert_eq(_region(&"cross", zone, -0.5, 0, 0.0, true), R.ARM_R)


## Clinch and ground strikes come from straight ahead: not all of them on the same side.
func test_hits_from_the_front_take_turns() -> void:
	var seen := {}
	for n in 8:
		seen[_region(&"g_body", &"body", 0.05, n)] = true
	assert_eq(seen.size(), 2)


## Every strike of the game has a region on the part of the body it hits.
func test_every_strike_has_a_region() -> void:
	var ids: Array = StrikeData.STRIKES.keys() + GrappleData.STRIKES.keys() + FollowUpData.MOVES.keys()
	for id: StringName in ids:
		for n in 12:
			for side: float in [-1.0, 0.0, 1.0]:
				var head := _region(id, &"head", side, n)
				assert_true(head >= R.EYE_L and head <= R.JAW_R, "%s head %d" % [id, head])
				var body := _region(id, &"body", side, n)
				assert_true(body >= R.RIBS_L and body <= R.CHEST, "%s body %d" % [id, body])


func test_redness_fades_and_wear_stays() -> void:
	var m := FightMarks.new()
	m.add(R.EYE_L, 5.0)
	var fresh := m.red(R.EYE_L)
	assert_true(fresh > 0.5, "seen at once: %.2f" % fresh)
	assert_near(m.bruise(R.EYE_L), 0.0, 1e-6, "one hit is no bruise")
	for i in 60 * 120:
		m.update(1.0 / 60.0, 1.0)
	var later := m.red(R.EYE_L)
	assert_true(later < fresh * 0.6 and later > 0.1, "fades to the lasting part: %.2f" % later)
	assert_near(m.wear[R.EYE_L], 5.0 / FightMarks.FULL_HEAD, 1e-5)
	assert_near(m.red(R.EYE_R), 0.0, 1e-6, "only where he was hit")


func test_marks_grow_with_every_hit_up_to_a_limit() -> void:
	var m := FightMarks.new()
	var last := 0.0
	for i in 30:
		m.add(R.SIDE_R, 6.0)
		var b := m.bruise(R.SIDE_R)
		assert_true(b >= last and b <= 1.0 and m.red(R.SIDE_R) <= 1.0)
		last = b
	assert_near(last, 1.0, 1e-5)


func test_sweat_grows_faster_when_tired() -> void:
	var fit := FightMarks.new()
	var tired := FightMarks.new()
	for i in 60 * 60:
		fit.update(1.0 / 60.0, 1.0)
		tired.update(1.0 / 60.0, 0.1)
	assert_true(fit.sweat > FightMarks.SWEAT_START)
	assert_true(tired.sweat > fit.sweat + 0.1)
	for i in 60 * 600:
		tired.update(1.0 / 60.0, 0.0)
	assert_near(tired.sweat, FightMarks.SWEAT_MAX, 1e-5)


static func _fighter() -> Fighter:
	var f := Fighter.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(f)
	f.setup(FighterAttributes.ARCHETYPES[&"striker"], &"red")
	f.render_update(1.0, 1.0 / 60.0)
	return f


static func _skin(f: Fighter, part: String) -> ShaderMaterial:
	return (f.visual.skeleton.get_node(part) as MeshInstance3D).get_surface_override_material(0) as ShaderMaterial


func test_the_skin_shows_the_marks_until_the_next_fight() -> void:
	var f := _fighter()
	var head := _skin(f, "Face")
	var body := _skin(f, "Body")
	assert_true(head.get_shader_parameter("marked") != true and body.get_shader_parameter("marked") != true, "clean at the start")
	f.marks.add(R.EYE_R, 40.0)
	f.marks.add(R.ARM_R, 5.0)
	f.render_update(1.0, 1.0 / 60.0)
	assert_eq(head.get_shader_parameter("marked"), true)
	assert_eq(head.get_shader_parameter("swells"), true)
	assert_true((head.get_shader_parameter("bruise_a") as Vector4).y > 0.5, "second channel: right eye")
	assert_true((body.get_shader_parameter("red_b") as Vector4).w > 0.2, "last channel: right forearm")
	assert_eq(body.get_shader_parameter("swells"), false, "only the face swells")
	f.combat.new_round()
	f.render_update(1.0, 1.0 / 60.0)
	assert_eq(head.get_shader_parameter("swells"), true, "a break does not heal")
	f.reset_combat()
	f.render_update(1.0, 1.0 / 60.0)
	assert_eq(head.get_shader_parameter("marked"), false)
	assert_eq(head.get_shader_parameter("swells"), false)
	assert_eq(head.get_shader_parameter("red_a"), Vector4.ZERO)
	assert_near(float(head.get_shader_parameter("sweat")), FightMarks.SWEAT_START, FighterVisual.MARK_STEP * 1.01)
	f.free()


## The sheets match the regions: each channel is painted, on its own side, and on nothing else's.
func test_every_fighter_has_all_regions() -> void:
	for id: StringName in FighterVisual.ARCHETYPES:
		for part: String in FighterVisual.MARKS:
			for sheet: String in ["a", "b"]:
				var tex := load("res://assets/characters/%s/%s_%s_marks_%s.png" % [id, id, part, sheet]) as Texture2D
				if not assert_true(tex != null, "%s %s %s" % [id, part, sheet]):
					continue
				var img := tex.get_image()
				img.decompress()
				img.clear_mipmaps()
				img.convert(Image.FORMAT_RGBA8)
				var top := Color(0, 0, 0, 0)
				var clean := 0
				for y in range(0, img.get_height(), 8):
					for x in range(0, img.get_width(), 8):
						var c := img.get_pixel(x, y)
						for k in 4:
							top[k] = maxf(top[k], c[k])
						clean += 1 if c.r + c.g + c.b + c.a < 0.05 else 0
				for k in 4:
					assert_true(top[k] > 0.5, "%s %s_%s channel %d only %.2f" % [id, part, sheet, k, top[k]])
				assert_true(clean * 128 > img.get_width() * img.get_height(), "%s %s_%s: most of the skin stays clean" % [id, part, sheet])


## A swollen eye is a pad on the cheekbone. The lids stay nearly flat: blown up they look like a
## second eyeball in front of the eye.
func test_the_cheek_swells_and_the_lids_do_not() -> void:
	var eye := Vector2(0.0318, 1.6925)  # middle of the left eye in the rest pose
	for id: StringName in FighterVisual.ARCHETYPES:
		var img := (load("res://assets/characters/%s/%s_head_swell_a.png" % [id, id]) as Texture2D).get_image()
		var model := (load(FighterVisual.scene_path(id)) as PackedScene).instantiate()
		var arrays := (model.find_child("Face", true, false) as MeshInstance3D).mesh.surface_get_arrays(0)
		model.free()
		var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var lids := 0.0
		var cheek := 0.0
		var other := 0.0
		for i in pos.size():
			if pos[i].z < 0.05:
				continue
			var texel := Vector2i((uv[i] * Vector2(img.get_size())).floor()).clamp(Vector2i.ZERO, img.get_size() - Vector2i.ONE)
			var c := img.get_pixelv(texel)
			var d := Vector2(pos[i].x, pos[i].y) - eye
			if absf(d.x) < 0.010 and absf(d.y) < 0.006:
				lids = maxf(lids, c.r)
			elif absf(d.x) < 0.010 and d.y < -0.016 and d.y > -0.030:
				cheek = maxf(cheek, c.r)
			elif d.x < -0.055:
				other = maxf(other, c.r)
		assert_true(cheek > 0.6, "%s: cheek only %.2f" % [id, cheek])
		assert_true(lids < 0.25, "%s: lids %.2f" % [id, lids])
		assert_true(other < 0.02, "%s: the other eye %.2f" % [id, other])
