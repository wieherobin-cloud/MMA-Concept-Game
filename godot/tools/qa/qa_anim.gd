extends Node3D
## Looping animation sheet (not part of the game): one FighterVisual driven by a scripted
## CombatAnimState, rendered from the front-left and the side, one sheet per scenario in
## godot/build/qa/anim/<scenario>.png (rows: time, columns: frames every --qa-step s).
##   Godot.exe --path godot res://tools/qa/qa_anim.tscn -- --qa-anim=celebrate0[,celebrate1]
##       [--qa-len=8] [--qa-step=0.25] [--qa-arch=striker]
## Scenarios: celebrate0 / celebrate1 (variants of the winner's celebration), lost (loser
## standing), lost_sub (loser sitting after a tap: bottom of the stand-up with the choke).

const DT := 1.0 / 60.0
const TW := 240
const TH := 300

var _v: FighterVisual
var _a: CombatAnimState
var _cams: Array[Camera3D] = []
var _vps: Array[SubViewport] = []


func _ready() -> void:
	var scen := ["celebrate0", "celebrate1"]
	var len := 8.0
	var step := 0.25
	var arch := &"striker"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-anim="):
			scen = Array(a.substr(10).split(","))
		elif a.begins_with("--qa-len="):
			len = float(a.substr(9))
		elif a.begins_with("--qa-step="):
			step = float(a.substr(10))
		elif a.begins_with("--qa-arch="):
			arch = StringName(a.substr(10))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/qa/anim"))
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.6, 0.0)
	add_child(sun)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.22, 0.24, 0.27)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.55)
	add_child(env)
	var floor_m := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(6, 6)
	floor_m.mesh = pm
	add_child(floor_m)
	for i in 2:
		var vp := SubViewport.new()
		vp.size = Vector2i(TW, TH)
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		vp.world_3d = get_viewport().world_3d
		add_child(vp)
		var cam := Camera3D.new()
		cam.fov = 45.0
		vp.add_child(cam)
		cam.current = true
		_cams.append(cam)
		_vps.append(vp)
	for s: String in scen:
		await _run(s, arch, len, step)
	get_tree().quit()


func _run(scen: String, arch: StringName, len: float, step: float) -> void:
	if _v != null:
		_v.queue_free()
	_v = FighterVisual.new()
	add_child(_v)
	_v.setup(FighterAttributes.ARCHETYPES[arch])
	_a = CombatAnimState.new()
	if scen.begins_with("celebrate"):
		_v.animator.celebrate_variant = int(scen.substr(9))
	elif scen == "lost_sub":
		_a.grapple = &"standup"
		_a.grapple_role = &"bottom"
		_a.choke = 1.0
	var frames: Array[Image] = []
	var t := 0.0
	var next := 0.0
	var n := 0
	while t < len + 1e-4:
		if scen.begins_with("celebrate"):
			_a.celebrate = clampf(t / 0.8, 0.0, 1.0)
		elif scen.begins_with("lost"):
			_a.set(&"lost", 1.0)
		_v.update_visual(DT, 0.0, 0.0, _a)
		t += DT
		n += 1
		if t >= next:
			next += step
			_aim()
			await RenderingServer.frame_post_draw
			for vp in _vps:
				frames.append(vp.get_texture().get_image())
		elif n % 4 == 0:
			await get_tree().process_frame
	var per := frames.size() / 2
	var cols := mini(per, 12)
	var rows := ceili(per / float(cols))
	var sheet := Image.create(cols * TW, rows * 2 * TH, false, Image.FORMAT_RGB8)
	for i in per:
		for c in 2:
			var im := frames[i * 2 + c]
			im.convert(Image.FORMAT_RGB8)
			sheet.blit_rect(im, Rect2i(0, 0, TW, TH), Vector2i((i % cols) * TW, ((i / cols) * 2 + c) * TH))
	sheet.save_png(ProjectSettings.globalize_path("res://build/qa/anim/%s.png" % scen))


func _aim() -> void:
	var pos := [Vector3(1.6, 1.2, 2.6), Vector3(3.0, 1.0, 0.0)]
	for i in 2:
		_cams[i].global_position = pos[i]
		_cams[i].look_at(Vector3(0, 0.95, 0), Vector3.UP)
