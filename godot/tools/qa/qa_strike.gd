extends SceneTree
## Strikes in the real simulation against a visible opponent (not part of the game): measures
## how each one lands and draws it phase by phase.
##   godot --headless --path . --script res://tools/qa/qa_strike.gd             # numbers only
##   godot --path . --script res://tools/qa/qa_strike.gd -- --shots --only=lead_hook,uppercut
## Options: --only=<ids> --red=<archetype> --blue=<archetype> --dist=<m> --body --guard --shots
## --trace prints every step of the strike (overlap, and the points of --trace=<i,j,..> as
## BodyCollision parts, in the striker's frame: r = red, b = blue, e.g. --trace=r8,r10,b9).
## Without --red/--blue/--dist every pair and distance is measured. Sheets (one row per camera,
## one column per phase) go to build/qa/strike_<id>.png.
##
## Columns: gap = striking surface to the opponent's skin in the step of the hit (+ short,
## - inside), pen = deepest overlap of the two bodies during the strike (cm, with the parts),
## elbow = elbow above the shoulder and above the fist at the contact (cm).

const OUT := "res://build/qa/"
const DT := 1.0 / 60.0
const SETTLE := StrikeProbe.SETTLE
const DISTS: Array[float] = [0.75, 0.9, 1.05]
const TILE := Vector2i(300, 345)
const SHOT_U: Array[float] = [0.0, 0.45, 0.75, 1.0, 1.7, 2.3]


var _only := PackedStringArray()
var _probe := StrikeProbe.new()


func _initialize() -> void:
	var shots := false
	var reds: Array[StringName] = FighterVisual.ARCHETYPES.duplicate()
	var blues: Array[StringName] = FighterVisual.ARCHETYPES.duplicate()
	var dists := DISTS.duplicate()
	for a in OS.get_cmdline_user_args():
		var v := a.get_slice("=", 1)
		match a.get_slice("=", 0):
			"--only":
				_only = v.split(",")
			"--red":
				reds = [StringName(v)]
			"--blue":
				blues = [StringName(v)]
			"--dist":
				dists = [float(v)]
			"--body":
				_probe.low = true
			"--guard":
				_probe.guard = true
			"--shots":
				shots = true
			"--trace":
				_probe.trace = v.split(",")
	if _only.is_empty():
		for id: StringName in StrikeData.STRIKES:
			_only.append(id)
	if shots:
		_stage()
		await process_frame
		RenderingServer.render_loop_enabled = false
	for id in _only:
		if _probe.low and not bool(StrikeData.STRIKES[StringName(id)].can_target_body):
			continue
		if shots:
			await _sheet(StringName(id), reds[0], blues[0] if blues.size() == 1 else &"wrestler",
					dists[0] if dists.size() == 1 else 0.9)
			continue
		for r in reds:
			for b in blues:
				for d: float in dists:
					print(_probe.measure(root, StringName(id), r, b, d).text)
	quit()


# -----------------------------------------------------------------------------
# Pictures
# -----------------------------------------------------------------------------

var _vps: Array[SubViewport] = []


func _stage() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.size = Vector2i(64, 64)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.30, 0.32, 0.35)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.6, 0.6, 0.65)
	env.environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.8, 0.5, 0.0)
	sun.light_energy = 1.3
	root.add_child(sun)
	var mat := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	mat.mesh = pm
	root.add_child(mat)
	# Side on, over the striker's shoulder, from behind the opponent.
	for at: Array in [[Vector3(0.0, 1.25, 2.9), Vector3(0.0, 1.05, 0.0)], [Vector3(-1.5, 1.75, -2.2), Vector3(0.1, 1.15, 0.0)],
			[Vector3(1.9, 1.6, 1.9), Vector3(0.0, 1.15, 0.0)]]:
		var vp := SubViewport.new()
		vp.size = TILE
		vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
		vp.world_3d = root.world_3d
		vp.msaa_3d = Viewport.MSAA_4X
		root.add_child(vp)
		var cam := Camera3D.new()
		cam.fov = 40.0
		vp.add_child(cam)
		cam.look_at_from_position(at[0], at[1])
		cam.current = true
		_vps.append(vp)


func _sheet(id: StringName, r: StringName, b: StringName, d: float) -> void:
	var def: Dictionary = StrikeData.STRIKES[id]
	var s := _probe.open(root, id, r, b, d)
	var bc := BodyCollision.new()
	var sheet := Image.create_empty(TILE.x * SHOT_U.size(), TILE.y * _vps.size(), false, Image.FORMAT_RGB8)
	var k := 0
	while s.t < SETTLE + 1.6 and k < SHOT_U.size():
		s.step()
		bc.resolve(s.red.visual, s.blue.visual, DT)
		var c: FighterCombatState = s.red.combat
		if c.strike == &"" and k > 0:
			break
		if c.strike == &"":
			continue
		var share := c.contact_share if c.has_hit else StrikeContact.SHARE_FREE
		if k == 3 and not c.has_hit and c.phase == &"active":
			continue
		if StrikeContact.phase_u(def, c.time_scale, c.elapsed, share) < SHOT_U[k]:
			continue
		# Only the pictures that are kept are drawn: the first frame uploads the new pose, the
		# second one is saved.
		RenderingServer.render_loop_enabled = true
		for i in 2:
			await process_frame
			for vp in _vps:
				vp.render_target_update_mode = SubViewport.UPDATE_ONCE
			await RenderingServer.frame_post_draw
		RenderingServer.render_loop_enabled = false
		for v in _vps.size():
			var img := _vps[v].get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(img, Rect2i(Vector2i.ZERO, TILE), Vector2i(TILE.x * k, TILE.y * v))
		k += 1
	s.finish()
	var name := "%sstrike_%s%s%s.png" % [OUT, id, "_body" if _probe.low else "", "_probe.guard" if _probe.guard else ""]
	sheet.save_png(ProjectSettings.globalize_path(name))
	print("wrote ", name)
