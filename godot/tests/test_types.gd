extends TestCase
## Every declaration in the scripts has a static type (tools/qa/type_check.gd, in a process of
## its own because it loads every script anew).


func test_every_declaration_has_a_type() -> void:
	var out: Array = []
	OS.execute(OS.get_executable_path(), PackedStringArray(["--headless", "--path",
			ProjectSettings.globalize_path("res://"), "--script", "res://tools/qa/type_check.gd"]), out)
	var done := false
	for line: String in "\n".join(PackedStringArray(out)).split("\n"):
		if line.begins_with("UNTYPED "):
			fail(line.trim_prefix("UNTYPED ").strip_edges())
		elif line.begins_with("TYPES_DONE "):
			done = int(line.trim_prefix("TYPES_DONE ")) > 100
	assert_true(done, "the check ran through all scripts")
