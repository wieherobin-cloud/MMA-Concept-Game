class_name ArenaPreview
extends Node3D
## Visual check / benchmark scene for the world layer (arena_preview.tscn).
##
##   --benchmark : cycles LOW -> ULTRA (~4 s each) at 1920x1080 windowed with vsync off,
##                 prints avg FPS, 1% low, draw calls and primitives per preset, saves a
##                 screenshot per preset (user:// and godot/build/screens/), then quits.
##   --shots     : saves screenshots from several camera angles at the current preset.
## Without arguments the placeholder fighters circle and the broadcast camera follows.

const WARMUP_S := 2.5
const MEASURE_S := 4.0
const SHOTS := [
	# name, camera position, look target
	["wide", Vector3(0.0, 9.0, 15.0), Vector3(0, 0.0, 0)],
	["fence_close", Vector3(3.2, 1.5, 2.6), Vector3(4.6, 1.0, 0.6)],
	["mat_logo", Vector3(0.0, 4.2, 3.6), Vector3(0, 0.0, 0.2)],
	["crowd", Vector3(-3.0, 2.4, 3.0), Vector3(-14.0, 2.0, -10.0)],
	["rig", Vector3(6.5, 2.0, 6.5), Vector3(0, 8.5, 0)],
]

var arena: Arena
var env_node: ArenaEnvironment
var camera: CameraController
var fighter_a: MeshInstance3D
var fighter_b: MeshInstance3D
var _t := 0.0
var _results: Array[Dictionary] = []
var _pose_mid := Vector3.INF  ## scripted fight centre for --shots (INF = animated)
var _pose_angle := 0.0


func _ready() -> void:
	env_node = ArenaEnvironment.new()
	add_child(env_node)
	arena = Arena.new()
	add_child(arena)
	camera = CameraController.new()
	add_child(camera)
	camera.current = true
	fighter_a = _make_fighter(Color(0.7, 0.08, 0.08))
	fighter_b = _make_fighter(Color(0.08, 0.2, 0.7))
	GameSettings.quality_changed.connect(_on_quality_changed)
	_on_quality_changed(GameSettings.quality)
	_place_fighters(0.0)
	var args := OS.get_cmdline_user_args()
	if "--benchmark" in args:
		_run_benchmark.call_deferred()
	elif "--shots" in args:
		_run_shots.call_deferred()


func _make_fighter(shorts: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.25
	cap.height = 1.8
	mi.mesh = cap
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.62, 0.45, 0.34)
	m.roughness = 0.55
	mi.material_override = m
	var shorts_mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.27
	cyl.bottom_radius = 0.27
	cyl.height = 0.35
	shorts_mi.mesh = cyl
	var sm := StandardMaterial3D.new()
	sm.albedo_color = shorts
	shorts_mi.material_override = sm
	shorts_mi.position = Vector3(0, -0.05, 0)
	mi.add_child(shorts_mi)
	add_child(mi)
	return mi


func _on_quality_changed(_q: int) -> void:
	var p: Dictionary = GameSettings.preset()
	arena.apply_quality(p)
	env_node.apply_quality(p)


func _place_fighters(t: float) -> void:
	# Fighters circle each other slowly, 1.6-3 m apart, drifting around the cage.
	var c := Vector3(sin(t * 0.21) * 1.6, 0, cos(t * 0.17) * 1.2)
	var a := t * 0.35
	var sep := 2.3 + 0.7 * sin(t * 0.6)
	var d := Vector3(cos(a), 0, sin(a)) * sep * 0.5
	fighter_a.position = c - d + Vector3(0, 0.9, 0)
	fighter_b.position = c + d + Vector3(0, 0.9, 0)


func _process(delta: float) -> void:
	_t += delta
	if _pose_mid == Vector3.INF:
		_place_fighters(_t)
	else:
		var d := Vector3(cos(_pose_angle), 0, sin(_pose_angle)) * 1.1
		fighter_a.position = _pose_mid - d + Vector3(0, 0.9, 0)
		fighter_b.position = _pose_mid + d + Vector3(0, 0.9, 0)
	camera.update_camera(delta, fighter_a.position - Vector3(0, 0.9, 0), fighter_b.position - Vector3(0, 0.9, 0))
	arena.update_visual(_t)


func _setup_window() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	var screen := DisplayServer.window_get_current_screen()
	DisplayServer.window_set_position(DisplayServer.screen_get_position(screen))
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	Engine.max_fps = 0


func _screens_dir() -> String:
	var dir := ProjectSettings.globalize_path("res://build/screens")
	DirAccess.make_dir_recursive_absolute(dir)
	return dir


func _save_shot(file_name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var user_path := "user://" + file_name
	img.save_png(user_path)
	DirAccess.copy_absolute(ProjectSettings.globalize_path(user_path), _screens_dir().path_join(file_name))
	print("screenshot: ", _screens_dir().path_join(file_name))


func _run_benchmark() -> void:
	_setup_window()
	await get_tree().create_timer(0.5).timeout
	print("viewport size: ", get_viewport().get_visible_rect().size, " window: ", DisplayServer.window_get_size())
	print("GPU: ", RenderingServer.get_video_adapter_name(), " | ", RenderingServer.get_video_adapter_api_version())
	for q in 4:
		GameSettings.set_quality(q, false)
		var t0 := Time.get_ticks_usec()
		while Time.get_ticks_usec() - t0 < int(WARMUP_S * 1e6):
			await get_tree().process_frame
		var frame_times: PackedFloat32Array = []
		var draw_calls := 0
		var prims := 0
		var objs := 0
		var last := Time.get_ticks_usec()
		var start := last
		while Time.get_ticks_usec() - start < int(MEASURE_S * 1e6):
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			frame_times.append((now - last) / 1000.0)
			last = now
			draw_calls = maxi(draw_calls, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
			prims = maxi(prims, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
			objs = maxi(objs, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME))
		var total_ms := 0.0
		for ft in frame_times:
			total_ms += ft
		var sorted := frame_times.duplicate()
		sorted.sort()
		var n_low := maxi(1, int(sorted.size() * 0.01))
		var worst := 0.0
		for i in n_low:
			worst += sorted[sorted.size() - 1 - i]
		worst /= n_low
		var res := {
			"preset": GameSettings.quality_name(q),
			"avg_fps": snappedf(frame_times.size() / (total_ms / 1000.0), 0.1),
			"low1_fps": snappedf(1000.0 / worst, 0.1),
			"avg_ms": snappedf(total_ms / frame_times.size(), 0.01),
			"draw_calls": draw_calls, "primitives": prims, "objects": objs,
			"frames": frame_times.size(),
			"vram_mb": snappedf(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0, 1),
		}
		_results.append(res)
		print("BENCH ", JSON.stringify(res))
		await _save_shot("arena_%s.png" % GameSettings.quality_name(q).to_lower())
	var f := FileAccess.open("user://world_benchmark.json", FileAccess.WRITE)
	f.store_string(JSON.stringify(_results, "  "))
	f.close()
	DirAccess.copy_absolute(ProjectSettings.globalize_path("user://world_benchmark.json"), _screens_dir().path_join("world_benchmark.json"))
	get_tree().quit()


func _run_shots() -> void:
	_setup_window()
	await get_tree().create_timer(2.0).timeout
	await _save_shot("shot_broadcast_%s.png" % GameSettings.quality_name().to_lower())
	# Occlusion checks: fight at the centre, against the fence on several sides, while the
	# camera orbits (the fighter line rotates, the camera follows at <= 1.4 rad/s).
	var poses := [[Vector3(0, 0, 0), 0.0], [Vector3(0, 0, 3.3), 0.0], [Vector3(-3.3, 0, 0), 1.2], [Vector3(2.4, 0, -2.4), 2.2]]
	for i in poses.size():
		_pose_mid = poses[i][0]
		_pose_angle = poses[i][1]
		camera.reset()
		for k in 30:
			await get_tree().process_frame
		await _save_shot("shot_occlusion_%d.png" % i)
	# Orbit: rotate the fighter line for 1.2 s and shoot mid-swing.
	_pose_mid = Vector3(1.0, 0, 1.5)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 1200:
		_pose_angle += 0.03
		await get_tree().process_frame
	await _save_shot("shot_occlusion_orbit.png")
	set_process(false)
	for s: Array in SHOTS:
		camera.look_at_from_position(s[1], s[2], Vector3.UP)
		for i in 20:
			await get_tree().process_frame
		await _save_shot("shot_%s.png" % s[0])
	get_tree().quit()
