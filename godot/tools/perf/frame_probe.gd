extends SceneTree
## Windowed frame-time probe of the real game (GPU): startup while the audio is being
## synthesized, the title menu open over the AI demo, and the same demo with the menu hidden.
##   Godot_v4.8-stable_win64.exe --path godot --script res://tools/perf/frame_probe.gd [-- --quality=2]
## Prints avg / p99 frame time, FPS and Godot's TIME_PROCESS / TIME_PHYSICS_PROCESS per phase.

const PHASE_S := 6.0
const WARMUP_S := 1.0

var game: Node  # Game (untyped: game.gd must not compile before the autoloads exist)
var _phase := -1
var _t := 0.0
var _frames := PackedFloat32Array()
var _proc := PackedFloat32Array()
var _phys := PackedFloat32Array()
var _phases: Array[StringName] = [&"startup_synth", &"menu_hidden_settle", &"menu_title", &"menu_hidden", &"menu_title_again", &"menu_hidden_again"]
var _quality := 2


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--quality="):
			_quality = int(a.substr(10))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
	DisplayServer.window_set_size(Vector2i(1920, 1080))
	DisplayServer.window_set_position(DisplayServer.screen_get_position())
	_boot.call_deferred()


## Deferred so the autoloads (GameSettings) are registered before game.gd compiles.
func _boot() -> void:
	if root.get_node_or_null(^"GameSettings") == null:
		var gs: Node = (load("res://scripts/core/game_settings.gd") as GDScript).new()
		gs.name = "GameSettings"
		root.add_child(gs)
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	_set_quality()
	_next()


func _next() -> void:
	if _phase >= 0:
		_report()
	_phase += 1
	_t = 0.0
	_frames.clear()
	_proc.clear()
	_phys.clear()
	if _phase >= _phases.size():
		quit(0)
		return
	var p := _phases[_phase]
	if game.menu:
		if p.begins_with(&"menu_title"):
			game.menu.show_title()
		elif p.begins_with(&"menu_hidden"):
			game.menu.hide_all()


func _process(delta: float) -> bool:
	if game == null or _phase < 0:
		return false
	if _phase >= _phases.size():
		return false
	_t += delta
	for f: Variant in [game.red, game.blue]:
		if f.health.head < 40.0 or f.health.body < 40.0 or minf(f.health.leg_l, f.health.leg_r) < 40.0:
			f.health.reset()
		f.combat.daze = 0.0
		f.combat.knockdowns = 0
	# startup phase: no warm-up, measure from the first frames while synthesis runs.
	var warm := 0.0 if _phase == 0 else WARMUP_S
	if _t > warm:
		_frames.append(delta * 1000.0)
		if _phase == 0 and delta > 0.03:
			print("[probe] startup hitch %.1f ms at t=%.2f s (frame %d), audio ready: %s" % [delta * 1000.0, _t, _frames.size(), game.audio.is_ready()])
		_proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
		_phys.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	var end := (5.0 if _phase == 0 else warm + PHASE_S)
	if _phase == 0 and game.audio.is_ready():
		end = minf(end, _t)
	if _t >= end:
		_next()
	return false


static func _stats(a: PackedFloat32Array) -> Vector3:
	if a.is_empty():
		return Vector3.ZERO
	var s := a.duplicate()
	s.sort()
	var tot := 0.0
	for x in s:
		tot += x
	return Vector3(tot / s.size(), s[clampi(int(s.size() * 0.99), 0, s.size() - 1)], s[s.size() - 1])


func _report() -> void:
	var f := _stats(_frames)
	var pr := _stats(_proc)
	var ph := _stats(_phys)
	print("[probe] %-18s q%d  frames %5d  avg %.2f ms (%.0f FPS)  p99 %.2f  max %.2f | process avg %.3f p99 %.3f | physics avg %.3f p99 %.3f ms%s" % [
		_phases[_phase], _quality, _frames.size(), f.x, 1000.0 / maxf(0.001, f.x), f.y, f.z, pr.x, pr.y, ph.x, ph.y,
		"  (audio ready: %s)" % game.audio.is_ready() if _phase == 0 else ""])


## GameSettings is an autoload: not a compile-time identifier in a --script main loop.
func _set_quality() -> void:
	var gs := root.get_node_or_null(^"GameSettings")
	if gs:
		gs.call(&"set_quality", _quality, false)
	else:
		push_warning("GameSettings autoload not found; quality unchanged")
