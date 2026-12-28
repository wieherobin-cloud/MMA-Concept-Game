class_name MenuPreview
extends Node3D
## Visual test bed for the Phase 6 menus (scenes/menu_preview.tscn): the real arena with
## two idle fighters behind the MainMenu.
##
##   -- --screen=<title|select|settings|controls|pause|results>   show one screen
##   -- --shots     saves every screen as build/screens/menu_<screen>.png (1920x1080
##                  windowed, GUI binary), then quits.
## Signals are printed so the flow can be clicked through by hand.

const SHOT_ORDER: Array[StringName] = [&"title", &"select", &"settings", &"controls", &"pause", &"results"]
const SAMPLE_STATS := {
	"winner": 0, "method": &"ko", "finish": "Head kick", "round": 1, "time": 192.4,
	"red_id": &"striker", "blue_id": &"wrestler",
	"red": {"thrown": 64, "landed": 31, "blocked": 18, "takedowns": 0, "knockdowns": 2},
	"blue": {"thrown": 49, "landed": 17, "blocked": 22, "takedowns": 3, "knockdowns": 0},
}

var menu: MainMenu
var hud: Hud
var arena: Arena
var env_node: ArenaEnvironment
var camera: CameraController
var red: Fighter
var blue: Fighter
var _t := 0.0


func _ready() -> void:
	InputSetup.register_actions()
	var args := OS.get_cmdline_user_args()
	var shots := "--shots" in args
	if shots:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(Vector2i(1920, 1080))
		DisplayServer.window_set_position(Vector2i(0, 0))
	env_node = ArenaEnvironment.new()
	add_child(env_node)
	arena = Arena.new()
	add_child(arena)
	camera = CameraController.new()
	add_child(camera)
	camera.current = true
	var gs := get_node_or_null(^"/root/GameSettings")
	if gs:
		arena.apply_quality(gs.call(&"preset"))
		env_node.apply_quality(gs.call(&"preset"))
	red = Fighter.new()
	red.setup(FighterAttributes.ARCHETYPES[&"striker"], &"red")
	blue = Fighter.new()
	blue.setup(FighterAttributes.ARCHETYPES[&"wrestler"], &"blue")
	add_child(red)
	add_child(blue)
	red.movement.reset(-1.2, 0.0, PI / 2.0)
	blue.movement.reset(1.2, 0.0, -PI / 2.0)
	camera.reset()
	hud = Hud.new()
	add_child(hud)
	hud.set_fighters(red.def, blue.def)

	menu = MainMenu.new()
	menu.apply_saved_settings = false
	add_child(menu)
	for s: String in ["fight_requested", "demo_requested", "rematch_requested", "resume_requested",
			"quit_requested", "pause_requested", "main_menu_requested", "quality_selected"]:
		var sig := s
		menu.connect(s, func(a: Variant = null, b: Variant = null, c: Variant = null, d: Variant = null) -> void:
			print("signal ", sig, " ", [a, b, c, d].filter(func(x: Variant) -> bool: return x != null)))
	menu.quit_requested.connect(func() -> void: get_tree().quit())
	menu.rematch_requested.connect(func() -> void: menu.in_fight = true)

	var screen: StringName = &"title"
	for a: String in args:
		if a.begins_with("--screen="):
			screen = StringName(a.substr(9))
	if shots:
		_run_shots.call_deferred()
	else:
		_show(screen)


func _show(screen: StringName) -> void:
	# Like Game should: the fight HUD only shows under the overlay screens.
	hud.visible = screen == &"pause" or screen == &"results"
	match screen:
		&"title":
			menu.show_title()
		&"select":
			menu.show_select()
		&"settings":
			menu.show_title()
			menu._push(&"settings")
		&"controls":
			menu.show_title()
			menu._push(&"controls")
		&"pause":
			menu.show_pause("ROUND 1  ·  1:42")
		&"results":
			menu.show_results(SAMPLE_STATS)


func _process(delta: float) -> void:
	_t += delta
	for f: Fighter in [red, blue]:
		f.movement.prev_x = f.movement.x
		f.movement.prev_z = f.movement.z
		f.render_update(1.0, delta)
	camera.update_camera(delta, red.position, blue.position)
	arena.update_visual(_t)
	hud.update_combat(red, blue, _t * 1000.0)


func _run_shots() -> void:
	await get_tree().create_timer(1.2).timeout
	for s: StringName in SHOT_ORDER:
		_show(s)
		if s == &"select":
			# Show a focused card (preview) different from the selection.
			menu.fighter_card(1, 2).grab_focus()
		await get_tree().create_timer(1.0).timeout
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		var dir := ProjectSettings.globalize_path("res://build/screens")
		DirAccess.make_dir_recursive_absolute(dir)
		var out := dir.path_join("menu_%s.png" % s)
		img.save_png(out)
		print("screenshot: ", out, " (", img.get_width(), "x", img.get_height(), ")")
	get_tree().quit()
