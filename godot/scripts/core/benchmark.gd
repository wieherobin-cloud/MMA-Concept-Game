class_name Benchmark
extends Node
## In-game benchmark: `Godot_v4.8-stable_win64.exe --path godot -- --benchmark [--vsync]`.
## Both fighters move and strike continuously while each quality preset runs for
## SECONDS_PER_PRESET; FPS, 1% low, p99 frame time, draw calls and primitives are
## recorded per preset, a screenshot is saved, results go to user://benchmark.json
## (and build/benchmark.json in the project), then the app quits.

const SECONDS_PER_PRESET := 6.0
const WARMUP := 1.5
const AUDIO_TIMEOUT := 10.0

var _game: Game
var _presets: Array[int] = []
var _index := -1
var _t := 0.0
var _frames: PackedFloat32Array = PackedFloat32Array()
var _draws := 0
var _prims := 0
var _results: Array[Dictionary] = []
var _audio_wait := 0.0


func _init(game: Game) -> void:
	_game = game


func _ready() -> void:
	if not ("--vsync" in OS.get_cmdline_user_args()):
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# The project starts maximised; measure at exactly 1920x1080 without decorations.
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	DisplayServer.window_set_position(DisplayServer.screen_get_position())
	for q: int in GameSettings.Quality.values():
		_presets.append(q)
	# The first preset starts once FightAudio has finished its background synthesis (or
	# after AUDIO_TIMEOUT), so LOW is not measured while every core is synthesizing.


func _next() -> void:
	_index += 1
	if _index >= _presets.size():
		_finish()
		return
	GameSettings.set_quality(_presets[_index], false)  # do not overwrite the saved setting
	_game.reset_fight()
	_game.red.movement.reset(-0.5, 0.0, PI / 2.0)
	_game.blue.movement.reset(0.5, 0.0, -PI / 2.0)
	_t = 0.0
	_frames.clear()
	_draws = 0
	_prims = 0


func _process(delta: float) -> void:
	if _index < 0:
		_audio_wait += delta
		var audio_ready := _game.audio == null or _game.audio.is_ready()
		if audio_ready or _audio_wait >= AUDIO_TIMEOUT:
			print("Benchmark: audio %s after %.1f s" % ["ready" if audio_ready else "NOT ready (timeout)", _audio_wait])
			_next()
		return
	if _index >= _presets.size():
		return
	_t += delta
	_drive_fighters(delta)
	if _t > WARMUP:
		_frames.append(delta * 1000.0)
		_draws = maxi(_draws, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		_prims = maxi(_prims, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
	if _t >= WARMUP + SECONDS_PER_PRESET:
		_record()
		_next()


## The AI fights both corners (Game runs in demo mode during the benchmark). Health is
## kept topped up so the fight keeps going instead of ending in a KO mid-measurement.
func _drive_fighters(_delta: float) -> void:
	if _game.combat.fight_over:
		_game.reset_fight()
	for f: Fighter in [_game.red, _game.blue]:
		if f.health.head < 40.0 or f.health.body < 40.0 or minf(f.health.leg_l, f.health.leg_r) < 40.0:
			f.health.reset()
		f.combat.daze = 0.0
		f.combat.knockdowns = 0


func _record() -> void:
	var sorted := _frames.duplicate()
	sorted.sort()
	var n := sorted.size()
	var total := 0.0
	for f in sorted:
		total += f
	var avg_ms := total / maxf(1.0, n)
	# 1% low = average FPS of the slowest 1% of frames.
	var worst := maxi(1, n / 100)
	var worst_total := 0.0
	for i in worst:
		worst_total += sorted[n - 1 - i]
	var r := {
		"preset": GameSettings.Quality.keys()[_presets[_index]],
		"avg_fps": 1000.0 / avg_ms,
		"low1_fps": 1000.0 / (worst_total / worst),
		"p99_ms": sorted[clampi(int(n * 0.99), 0, n - 1)],
		"max_ms": sorted[n - 1],
		"frames": n,
		"draw_calls": _draws,
		"primitives": _prims,
		"vram_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
	}
	_results.append(r)
	print("[benchmark] %-6s avg %.1f FPS  1%% low %.1f  p99 %.2f ms  max %.2f ms  draws %d  prims %d  vram %.0f MB" % [
		r.preset, r.avg_fps, r.low1_fps, r.p99_ms, r.max_ms, r.draw_calls, r.primitives, r.vram_mb])
	var img := get_viewport().get_texture().get_image()
	var shot := "user://benchmark_%s.png" % String(r.preset).to_lower()
	img.save_png(shot)
	_copy_to_build(shot)


func _finish() -> void:
	var json := JSON.stringify({
		"gpu": RenderingServer.get_video_adapter_name(),
		"api": RenderingServer.get_video_adapter_api_version(),
		"resolution": "%dx%d" % [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
		"vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		"results": _results,
	}, "  ")
	var f := FileAccess.open("user://benchmark.json", FileAccess.WRITE)
	f.store_string(json)
	f.close()
	_copy_to_build("user://benchmark.json")
	print("[benchmark] done: ", ProjectSettings.globalize_path("user://benchmark.json"))
	get_tree().quit(0)


func _copy_to_build(user_path: String) -> void:
	var dir := ProjectSettings.globalize_path("res://build")
	DirAccess.make_dir_recursive_absolute(dir)
	DirAccess.copy_absolute(ProjectSettings.globalize_path(user_path), dir.path_join(user_path.get_file()))
