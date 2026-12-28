extends SceneTree
## Screenshots of the simulation hurt volumes (HurtVolumeView) over the rendered fighters:
##   Godot_v4.8-stable_win64.exe --path . --script res://tools/hitbox/hitbox_shots.gd
## (GUI build, needs a window). Writes build/qa/hitboxes_<state>.png for the first frame of
## each listed state category in the HurtScenarios sequences (side camera, idle off).

const OUT := "res://build/qa"
const WANT := {
	&"stand": ["stance", "walk_block", "block"],
	&"strikes": ["strike_jab_active", "strike_cross_body_active", "strike_rear_hook_active", "strike_uppercut_active",
		"strike_head_kick_active", "strike_leg_kick_active", "strike_body_kick_active", "hit_head"],
	&"damage": ["rocked", "body_hurt"],
	&"grapple": ["act_shoot", "act_sprawl"],
}

var _view: HurtVolumeView
var _cam: Camera3D


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	root.size = Vector2i(1280, 720)
	_run.call_deferred()


func _run() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.16, 0.17, 0.19)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6)
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.9, 0.5, 0.0)
	root.add_child(sun)
	var floor := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(8, 8)
	floor.mesh = pm
	root.add_child(floor)
	_cam = Camera3D.new()
	_cam.fov = 38.0
	root.add_child(_cam)
	_cam.look_at_from_position(Vector3(0.0, 1.15, 4.2), Vector3(0.0, 0.95, 0.0))
	_cam.current = true
	_view = HurtVolumeView.new()
	root.add_child(_view)
	_view.visible = true
	var pairs := [[&"striker", &"wrestler"], [&"wrestler", &"bjj"]]
	for pair: Array in pairs:
		for sq: StringName in WANT:
			var wanted: Array = WANT[sq].duplicate()
			var sc := HurtScenarios.new()
			sc.start(root, pair[0], pair[1], sq, false)
			_view.fighters = [sc.red, sc.blue]
			while not sc.done() and not wanted.is_empty():
				sc.step()
				for f: Fighter in [sc.red, sc.blue]:
					var cat := HurtScenarios.category(f, sc.combat.grapple)
					if cat in wanted:
						wanted.erase(cat)
						await process_frame
						await RenderingServer.frame_post_draw
						var file := "hitboxes_%s_%s_%s.png" % [pair[0], f.corner, cat]
						root.get_texture().get_image().save_png(ProjectSettings.globalize_path(OUT.path_join(file)))
						print("saved ", file)
			sc.finish()
	quit()
