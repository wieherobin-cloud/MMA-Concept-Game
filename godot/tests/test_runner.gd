extends SceneTree
## Headless test runner.
##   Godot_v4.8-stable_win64_console.exe --headless --path godot --import   (once / after new class_names)
##   Godot_v4.8-stable_win64_console.exe --headless --path godot --script res://tests/test_runner.gd
## Finds res://tests/test_*.gd whose instances extend TestCase, runs every method starting
## with `test_` on a fresh instance, prints PASS/FAIL lines and a summary, and quits with
## exit code 0 (all passed) or 1. Script errors logged during a test fail that test.
## Optional filter: `... --script res://tests/test_runner.gd -- --filter=<substring>`.

const TEST_DIR := "res://tests/"


class ErrorCatcher extends Logger:
	var errors: PackedStringArray = []
	var _mutex := Mutex.new()

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		_mutex.lock()
		errors.append("%s (%s:%d %s)" % [rationale if not rationale.is_empty() else code, file, line, function])
		_mutex.unlock()

	func take() -> PackedStringArray:
		_mutex.lock()
		var out := errors.duplicate()
		errors.clear()
		_mutex.unlock()
		return out


func _initialize() -> void:
	var filter := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			filter = arg.substr(9)

	var catcher := ErrorCatcher.new()
	OS.add_logger(catcher)

	var files := PackedStringArray()
	for f in DirAccess.get_files_at(TEST_DIR):
		var name := f.trim_suffix(".remap")
		if name.begins_with("test_") and name.ends_with(".gd") and name != "test_runner.gd" \
				and not files.has(name):
			files.append(name)
	files.sort()

	var passed := 0
	var failed := 0
	for file in files:
		var gd := load(TEST_DIR + file) as GDScript
		if gd == null or not gd.can_instantiate():
			print("FAIL %s — could not load script" % file)
			failed += 1
			continue
		var methods := PackedStringArray()
		for m in gd.get_script_method_list():
			var mname: String = m.name
			if mname.begins_with("test_") and not methods.has(mname):
				methods.append(mname)
		if methods.is_empty():
			continue
		for mname in methods:
			var label := "%s::%s" % [file, mname]
			if not filter.is_empty() and label.find(filter) < 0:
				continue
			catcher.take()
			var inst: Variant = gd.new()
			if not (inst is TestCase):
				break  # helper script with test-like names but not a TestCase
			var tc: TestCase = inst
			tc.call(mname)
			var errs := catcher.take()
			var problems := tc.failures.duplicate()
			for e in errs:
				problems.append("script error: " + e)
			if problems.is_empty():
				print("PASS %s" % label)
				passed += 1
			else:
				print("FAIL %s — %s" % [label, "; ".join(problems)])
				failed += 1

	OS.remove_logger(catcher)
	print("%d passed, %d failed" % [passed, failed])
	quit(0 if failed == 0 else 1)
