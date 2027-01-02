extends SceneTree
## Close-ups of single moves from the real simulation (HurtScenarios' step order plus the body
## collision pass), without arena or HUD, so it also runs on a machine without a GPU:
##   godot --path godot --script res://tools/qa/qa_closeup.gd -- --case=elbow [--red=striker]
##       [--blue=wrestler] [--dist=0.8] [--at=-6,-3,0,3] [--view=side,front] [--size=420x420] [--tag=x]
## Cases: every strike id (add ":body" for body level, ":guard" against a guard), "slip_l",
## "slip_r", "duck", "lean" (against a cross, "duck" against a hook), "clinch", "ko", "faces"
## (every face with fixed expressions), "sub_side_control", "sub_mount", "sub_guard", "sub_back" (the
## submission of that position up to the tap; ":fight" = the other one defends, ":tap" = steps counted from the tap, ":bell" = from the bell in the locked hold, ":break" = from the break, he escapes at once), every scene of PopScenes (qa_pops.gd: "dive_120_m", ...).
## `--at`: simulation steps relative to the contact (evades: too) or, for the others, from the
## start (PopScenes: the frame numbers qa_pops.gd prints).
## Writes build/qa/closeup_<case>[_<tag>].png: one row per view, one column per step.

const OUT := "res://build/qa"
const DT := 1.0 / 60.0
const VIEWS := {
	side = [Vector3(0.0, 1.45, 3.0), Vector3(0.0, 1.05, 0.0), 40.0],
	other = [Vector3(0.0, 1.45, -3.0), Vector3(0.0, 1.05, 0.0), 40.0],
	front = [Vector3(2.3, 1.7, 1.7), Vector3(0.0, 1.1, 0.0), 40.0],
	back = [Vector3(-2.3, 1.7, 1.7), Vector3(0.0, 1.1, 0.0), 40.0],
	head = [Vector3(0.1, 1.6, 1.7), Vector3(0.1, 1.45, 0.0), 26.0],
	headf = [Vector3(1.2, 1.7, 1.2), Vector3(0.1, 1.45, 0.0), 26.0],
	headb = [Vector3(0.1, 1.6, -1.7), Vector3(0.1, 1.45, 0.0), 26.0],
	wide = [Vector3(0.8, 1.7, 3.6), Vector3(0.6, 0.6, 0.0), 42.0],
	mat = [Vector3(0.6, 1.7, 4.0), Vector3(0.6, 0.5, 0.0), 44.0],
	g1 = [Vector3(-1.6, 1.3, 2.0), Vector3(0.0, 0.25, 0.0), 34.0],
	g2 = [Vector3(1.7, 1.2, 2.0), Vector3(0.0, 0.25, 0.0), 34.0],
	g3 = [Vector3(-1.0, 1.3, -2.3), Vector3(0.0, 0.25, 0.0), 34.0],
	g4 = [Vector3(0.05, 3.0, 0.0), Vector3(0.0, 0.2, 0.0), 34.0],
	top = [Vector3(0.6, 4.6, 0.9), Vector3(0.6, 0.2, 0.0), 44.0],
}
## Views that look at the point between the two heads (clinch, ground): direction to the camera in
## the red fighter's frame (x = his left, z = forward).
const HEADS := {
	heads_r = Vector3(-1.0, 0.2, 0.1),
	heads_l = Vector3(1.0, 0.2, 0.1),
	heads_f = Vector3(-0.55, 0.45, 1.0),
	heads_b = Vector3(-0.55, 0.45, -1.0),
	heads_t = Vector3(-0.2, 1.0, 0.15),
}
## The same with the middle between both bodies, from further away and in world directions.
const PAIR := {
	pair_s = Vector3(0.0, 0.25, 1.0),
	pair_o = Vector3(0.0, 0.25, -1.0),
	pair_f = Vector3(1.0, 0.45, 0.6),
	pair_b = Vector3(-1.0, 0.45, 0.6),
	pair_t = Vector3(0.0, 1.0, 0.12),
}
const EVADES := { slip_l = &"cross", slip_r = &"cross", duck = &"lead_hook", lean = &"jab" }


## The fight without a script: only the commands given by _case().
class Manual extends HurtScenarios:
	var guard := false

	func _script(_r: Fighter, b: Fighter) -> void:
		b.commands.block = guard


var _arg := {}
var _vp: SubViewport
var _cam: Camera3D
var _bc := BodyCollision.new()
var _s: HurtScenarios


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_arg[kv[0]] = kv[1] if kv.size() > 1 else "1"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.size = Vector2i(64, 64)
	root.disable_3d = true
	_stage()
	_run()


func _stage() -> void:
	var size := String(_arg.get("size", "420x420")).split("x")
	_vp = SubViewport.new()
	_vp.size = Vector2i(int(size[0]), int(size[1]))
	_vp.own_world_3d = true
	_vp.msaa_3d = Viewport.MSAA_2X
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(_vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.20, 0.21, 0.24)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.6, 0.6, 0.66)
	e.ambient_light_energy = 0.7
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	_vp.add_child(env)
	for l: Array in [[Vector3(-0.9, 0.5, 0.0), 1.3, true], [Vector3(-0.5, -2.4, 0.0), 0.6, false]]:
		var sun := DirectionalLight3D.new()
		sun.rotation = l[0]
		sun.light_energy = l[1]
		sun.shadow_enabled = l[2]
		sun.directional_shadow_max_distance = 8.0
		_vp.add_child(sun)
	var mat := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(9, 9)
	mat.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.55, 0.56, 0.56)
	mat.material_override = fm
	_vp.add_child(mat)
	_cam = Camera3D.new()
	_vp.add_child(_cam)
	_cam.current = true


func _step(n := 1) -> void:
	for i in n:
		_s.step()
		_bc.resolve(_s.red.visual, _s.blue.visual, DT)


func _run() -> void:
	await process_frame
	for c in String(_arg.get("case", "jab")).split(","):
		await _case(c)
	quit()


## Every face with fixed expressions [blink, pain]: one row per fighter.
const EXPRESSIONS := [[0.0, 0.0], [0.5, 0.0], [0.85, 0.15], [1.0, 0.0], [0.43, 1.0], [0.0, 1.0]]


func _faces() -> void:
	var size := _vp.size
	var sheet := Image.create(size.x * EXPRESSIONS.size(), size.y * 3, false, Image.FORMAT_RGB8)
	for row in 3:
		var v := FighterVisual.new()
		_vp.add_child(v)
		v.setup(FighterAttributes.ARCHETYPES[HurtProxy.ARCH_IDS[row]])
		v.update_visual(DT, 0.0, 0.0, CombatAnimState.new())
		var x := v.skeleton.global_transform * v.skeleton.get_bone_global_pose(v.rig.b_head)
		var fwd := (x.basis.orthonormalized() * v.rig.rest_g[v.rig.b_head].basis.inverse()) * Vector3(0.0, 0.0, 1.0)
		var c := x.origin + x.basis.y.normalized() * 0.08
		_cam.fov = 13.0
		_cam.position = c + (fwd + Vector3(0.25, 0.0, 0.0)).normalized() * 0.8
		_cam.look_at(c, x.basis.y.normalized())
		for col in EXPRESSIONS.size():
			v.face.show_expression(EXPRESSIONS[col][0], EXPRESSIONS[col][1])
			_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var im := _vp.get_texture().get_image()
			im.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(im, Rect2i(Vector2i.ZERO, size), Vector2i(col * size.x, row * size.y))
		v.free()
	sheet.save_png(ProjectSettings.globalize_path(OUT.path_join("closeup_faces%s.png" % (("_" + String(_arg.tag)) if _arg.has("tag") else ""))))
	print("closeup_faces")


func _case(name: String) -> void:
	if name == "faces":
		await _faces()
		return
	var parts := name.split(":")
	var id := StringName(parts[0])
	var strike: StringName = EVADES.get(id, id)
	var is_strike := StrikeData.STRIKES.has(strike)
	var def: Dictionary = StrikeData.STRIKES[strike] if is_strike else {}
	if PopScenes.all().has(name):
		await _scene(name)
		return
	var manual := Manual.new()
	_s = manual
	_s.start(_vp, StringName(_arg.get("red", "striker")), StringName(_arg.get("blue", "wrestler")), &"manual")
	_bc = BodyCollision.new()
	var d := float(_arg.get("dist", "0.95"))
	_s.red.movement.reset(-d / 2.0, 0.0, PI / 2.0)
	_s.blue.movement.reset(d / 2.0, 0.0, -PI / 2.0)
	manual.guard = parts.has("guard")
	_step(40)
	var at: Array[int] = []
	for x in String(_arg.get("at", "-8,-4,-1,0,3,8" if is_strike else "10,20,30,45,60,90")).split(","):
		at.append(int(x))
	var hit_at := 0
	if is_strike:
		_s.red.commands.strike = strike
		_s.red.commands.body_level = parts.has("body")
		hit_at = ceili(StrikeContact.contact_time(def, 1.0) * 60.0)
	elif id == &"clinch":
		_s.combat.grapple.force_roll = 0.0
		_s.red.commands.grapple = &"clinch"
	elif id == &"neck":
		# Standing guillotine: as he shoots, with ":sprawl" once he is stuffed.
		_s.combat.grapple.force_roll = 0.0
		_s.blue.commands.grapple = &"takedown"
		_step(int(_arg.get("wait", "8")))
		if parts.has("sprawl"):
			_s.combat.grapple.force_roll = 0.99
			_s.red.commands.grapple = &"takedown"
			_step(int(_arg.get("then", "32")))
			_s.combat.grapple.force_roll = 0.0
		_s.red.commands.grapple = &"advance"
	elif String(id).begins_with("sub_"):
		var g := _s.combat.grapple
		g.force_roll = 0.0
		g.debug_enter(StringName(String(id).trim_prefix("sub_")), 0, _s.red, _s.blue)
		_step(45)
		var by := _s.red if g.choker() == 0 else _s.blue
		by.commands.grapple = &"takedown" if g.choker() == 0 else &"advance"
		for more: StringName in GrappleData.MORE_SUBS:
			if parts.has(String(more)):
				var m: Dictionary = GrappleData.MORE_SUBS[more]
				by.commands.grapple = &""
				by = _s.red if m.role == &"top" else _s.blue
				by.commands.grapple = &"takedown" if m.role == &"top" else &"advance"
				by.commands.grapple_dir = m.side
		if parts.has("tap"):
			for n in 1200:
				if _s.combat.fight_over:
					break
				_step()
			print("tap at %.1f s" % _s.t)
		if parts.has("bell") or parts.has("break"):
			while not g.choke_active:
				_step()
			_step(30)
			if parts.has("bell"):
				_s.combat.stop_play(_s.red.combat, _s.blue.combat)
			else:
				g.choke = 0.001
	elif id == &"ko":
		_s.blue.health.head = 3.0
		_s.red.commands.strike = &"cross"
	var before := func(n: int) -> void:
		if EVADES.has(String(id)) and n == maxi(hit_at - int(_arg.get("lead", "9")), 0):
			_s.blue.commands.evade = id
		if parts.has("break") and _s.combat.grapple.state == StringName(String(id).trim_prefix("sub_")):
			(_s.blue if _s.combat.grapple.choker() == 0 else _s.red).commands.grapple = &"advance"
		if parts.has("fight") and n % 12 == 0 and _s.combat.grapple.choke_active:
			(_s.blue if _s.combat.grapple.choker() == 0 else _s.red).commands.grapple = &"advance"
	var file := await _film(name, at.map(func(k: int) -> int: return hit_at + k), before)
	print("%s: steps %s, contact at %d, blue zone %s head %.0f body %.0f" % [file, at, hit_at, _s.blue.combat.last_hit_zone,
			_s.blue.health.head, _s.blue.health.body])
	_s.finish()


## A scene of PopScenes, pictures at the frames `--at`.
func _scene(name: String) -> void:
	_s = PopScenes.open(_vp, name, StringName(_arg.get("red", "striker")), StringName(_arg.get("blue", "wrestler")))
	_bc = BodyCollision.new()
	if name.begins_with("cage_") and _vp.get_node_or_null("Fence") == null:
		_fence()
	var at: Array[int] = []
	for x in String(_arg.get("at", "30,60,90,120")).split(","):
		at.append(int(x) + 1)
	print("%s: frames %s" % [await _film(name, at, Callable()), _arg.get("at", "30,60,90,120")])
	_s.finish()


## The fence on the +X side, where the scenes at the cage play: its wires in the plane of the cage.
func _fence() -> void:
	var fence := Node3D.new()
	fence.name = "Fence"
	_vp.add_child(fence)
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.10, 0.10, 0.12)
	for k in 27:
		_wire(fence, m, Vector3(Arena.CAGE_INRADIUS, Arena.FENCE_HEIGHT * 0.5, (k - 13) * 0.14), Vector3(0.008, Arena.FENCE_HEIGHT, 0.008))
	for k in 13:
		_wire(fence, m, Vector3(Arena.CAGE_INRADIUS, k * 0.14, 0.0), Vector3(0.008, 0.008, 3.7))
	_wire(fence, m, Vector3(Arena.CAGE_INRADIUS, Arena.FENCE_HEIGHT, 0.0), Vector3(0.07, 0.07, 3.7))


func _wire(parent: Node3D, m: Material, at: Vector3, size: Vector3) -> void:
	var w := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	w.mesh = b
	w.material_override = m
	w.position = at
	parent.add_child(w)


## Runs the fight and takes a picture after each number of steps in `steps` from every view.
## `before` is called with the step count before every step. Returns the file name.
func _film(name: String, steps: Array, before: Callable) -> String:
	var views := String(_arg.get("view", "side,front")).split(",")
	var size := _vp.size
	var sheet := Image.create(size.x * steps.size(), size.y * views.size(), false, Image.FORMAT_RGB8)
	var n := 0
	for k in steps.size():
		while n < int(steps[k]):
			if before.is_valid():
				before.call(n)
			_step()
			n += 1
		# After many steps without a picture the first one still culls with the old bounds.
		_aim(views[0])
		_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		for v in views.size():
			_aim(views[v])
			_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
			var im := _vp.get_texture().get_image()
			im.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(im, Rect2i(Vector2i.ZERO, size), Vector2i(k * size.x, v * size.y))
	var file := "closeup_%s%s.png" % [name.replace(":", "_"), ("_" + String(_arg.tag)) if _arg.has("tag") else ""]
	sheet.save_png(ProjectSettings.globalize_path(OUT.path_join(file)))
	return file


## "face_red" / "face_blue" look at that fighter's face from his front, "hands_red" / "hands_blue"
## at his gloves; others from VIEWS.
func _aim(view: String) -> void:
	var f: Fighter = _s.red if view.ends_with("red") else _s.blue
	if view.begins_with("hands"):
		var rig := f.visual.rig
		var body := f.visual.global_transform * f.visual.model.transform
		var at := body * ((rig.fist_pos[0] + rig.fist_pos[1]) * 0.5)
		_cam.fov = 26.0
		_cam.position = at + f.global_transform.basis * Vector3(0.55, 0.25, 1.0).normalized() * 1.5
		_cam.look_at(at)
		return
	if HEADS.has(view):
		var mid := Vector3.ZERO
		for g: Fighter in [_s.red, _s.blue]:
			mid += (g.visual.global_transform * g.visual.model.transform) * g.visual.rig.head_pos * 0.5
		_cam.fov = 26.0
		_cam.position = mid + _s.red.global_transform.basis * (HEADS[view] as Vector3).normalized() * 2.0
		_cam.look_at(mid)
		return
	if PAIR.has(view):
		var at := Vector3.ZERO
		for g: Fighter in [_s.red, _s.blue]:
			var x := g.visual.global_transform * g.visual.model.transform
			at += (x * g.visual.rig.head_pos + x.origin) * 0.25
		at.y = 0.55
		_cam.fov = 34.0
		_cam.position = at + (PAIR[view] as Vector3).normalized() * 3.6
		_cam.look_at(at)
		return
	if view.begins_with("face"):
		var sk := f.visual.skeleton
		var x := sk.global_transform * sk.get_bone_global_pose(f.visual.rig.b_head)
		var fwd := (x.basis.orthonormalized() * f.visual.rig.rest_g[f.visual.rig.b_head].basis.inverse()) * Vector3(0.0, 0.0, 1.0)
		var c := x.origin + x.basis.y.normalized() * 0.07
		var up := x.basis.y.normalized()
		_cam.fov = 26.0
		_cam.position = c + (fwd * 0.75 + up.cross(fwd) * 0.35).normalized() * 0.8
		_cam.look_at(c, up)
		return
	var w: Array = VIEWS[view]
	_cam.fov = w[2]
	_cam.position = w[0]
	_cam.look_at(w[1])
