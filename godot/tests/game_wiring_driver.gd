extends SceneTree
## Helper for test_game_wiring.gd (not a test file itself: no `test_` prefix).
## The test runner works before the root enters the tree, but Game's menu wiring calls
## get_tree() (pause), so the wiring checks run in a child process whose root IS in the tree:
##   Godot --headless --path godot --script res://tests/game_wiring_driver.gd
## Game is loaded at run time (not referenced here): a main-loop script is compiled before
## the autoloads (GameSettings) are registered.

var _started := false


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	load("res://tests/test_game_wiring.gd").run_checks(self)
	print("WIRING_DONE")
	quit(0)
	return false
