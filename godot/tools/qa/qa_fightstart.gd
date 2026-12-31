extends "res://tools/qa/qa_shots.gd"
## Timed screenshots right after FIGHT is pressed on the select screen (fighter visibility check).


func _menu_run() -> void:
	var menu := game.menu
	await _wait(3.0)
	menu.title_button(&"fight").pressed.emit()
	await _wait(1.0)
	menu._fight_button.pressed.emit()
	var t0 := Time.get_ticks_msec()
	for at: float in [1.6, 1.9, 2.0, 2.1, 2.3, 2.6, 3.0, 3.5]:
		var left: float = at - (Time.get_ticks_msec() - t0) / 1000.0
		if left > 0.0:
			await _wait(left)
		await _shot("start_%.1fs" % at)
		for f: Fighter in [game.red, game.blue]:
			var mi := f.visual.model.find_children("*", "MeshInstance3D", true, false)
			var vis := 0
			for m: MeshInstance3D in mi:
				if m.is_visible_in_tree():
					vis += 1
			_lines.append("   %s inside_tree %s visual_visible %s meshes %d visible %d  pos %s" % [f.corner, f.is_inside_tree(), f.visual.is_visible_in_tree(), mi.size(), vis, f.global_position])
