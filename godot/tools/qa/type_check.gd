extends SceneTree
## Lists every declaration without a static type in the project's scripts:
##   Godot --headless --path godot --script res://tools/qa/type_check.gd
## Godot only shows this warning (project.godot, debug/gdscript/warnings) in the editor. Here it
## counts as an error for one run, so it also shows up without the editor. tests/test_types.gd
## runs this in a process of its own, because it loads every script anew.
## Prints `UNTYPED <file>:<line> <message>` lines and TYPES_DONE <scripts>; exit code 1 if any.

const LEVEL := "debug/gdscript/warnings/untyped_declaration"
const DIRS: Array[String] = ["res://scripts", "res://tests", "res://tools"]
## Their loops get types with the open work on the AI balance.
const LATER: Array[String] = ["res://tests/ai_tactics.gd", "res://tests/test_ai_grapple.gd"]


class Collector extends Logger:
	var lines: PackedStringArray = []
	var _mutex := Mutex.new()

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		var text := rationale if not rationale.is_empty() else code
		if not text.contains("no static type"):
			return
		var entry := "UNTYPED %s:%d %s" % [file, line, text]
		_mutex.lock()
		if not lines.has(entry):  # a script others need is read more than once
			lines.append(entry)
		_mutex.unlock()


func _initialize() -> void:
	var files := PackedStringArray()
	for d: String in DIRS:
		_find(d, files)
	var log := Collector.new()
	OS.add_logger(log)
	ProjectSettings.set_setting(LEVEL, 2)
	ProjectSettings.settings_changed.emit()  # GDScript reads the level again; else a frame later
	for f: String in files:
		if not LATER.has(f) and f != get_script().resource_path:  # reloading itself would crash
			ResourceLoader.load(f, "GDScript", ResourceLoader.CACHE_MODE_IGNORE)
	OS.remove_logger(log)
	for l: String in log.lines:
		print(l)
	print("TYPES_DONE %d" % files.size())
	quit(0 if log.lines.is_empty() else 1)


func _find(dir: String, out: PackedStringArray) -> void:
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d: String in DirAccess.get_directories_at(dir):
		_find(dir.path_join(d), out)
