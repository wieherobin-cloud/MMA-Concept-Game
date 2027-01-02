extends Node
## Pictures of the clinch at the fence from the real game, driven through the controls like a
## player (not part of the game). Needs a window or xvfb-run:
##   xvfb-run -a godot --rendering-method gl_compatibility --fixed-fps 60 --path godot res://tools/qa/qa_clinch.tscn -- --nomenu
##       [--red=wrestler] [--blue=striker] [--story=press|turn|block|trip|legs|break|grip|ko|ko_legs] [--from=1.4] [--dir=right|up|down|left]
##       [--shots=40,120,...] [--size=1600x900] [--nohud] [--tag=x]
## Red ties up `from` m in front of the fence and pushes there; blue is played by the script. Every
## roll succeeds. Writes build/qa/clinch_<story>[_<tag>]_<step>.png and prints the state at each one.

const OUT := "res://build/qa"
const WARM_FRAMES := 5
const MOVES := {
	&"right": [&"move_right", Vector2(1, 0)], &"left": [&"move_left", Vector2(-1, 0)],
	&"up": [&"move_up", Vector2(0, -1)], &"down": [&"move_down", Vector2(0, 1)],
}

var game: Game
var _arg := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_arg[kv[0]] = kv[1] if kv.size() > 1 else "1"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var size := String(_arg.get("size", "1600x900")).split("x")
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(int(size[0]), int(size[1]))
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	game.camera.use_wall_clock = false
	game.p2_manual = true
	game.hud.set_debug_ui(false)
	game.hud.visible = not _arg.has("nohud")
	game.set_fighters(StringName(_arg.get("red", "wrestler")), StringName(_arg.get("blue", "striker")))
	_run()


func _run() -> void:
	var story := String(_arg.get("story", "press"))
	var move: Array = MOVES[StringName(_arg.get("dir", "right"))]
	var shots := PackedInt32Array(Array(String(_arg.get("shots", "40,100,160,220")).split(",")).map(func(s: String) -> int: return int(s)))
	var to: Vector2 = move[1]
	await get_tree().process_frame
	var at := 4.6 - float(_arg.get("from", "1.4"))
	var b := to * at
	var r := to * (at - 0.9)
	var yaw := atan2(to.x, to.y)
	game.red.movement.reset(r.x, r.y, yaw)
	game.blue.movement.reset(b.x, b.y, FighterMovement.wrap_angle(yaw + PI))
	game.combat.grapple.force_roll = 0.0
	# Only the frames before a picture are drawn. Needs --fixed-fps, and the compatibility renderer
	# (under Vulkan nothing is saved this way); take it out if the game ever gets GPU particles.
	RenderingServer.render_loop_enabled = false
	var g := game.combat.grapple
	for step in shots[shots.size() - 1] + 1:
		if step == 20:
			game.red.commands.grapple = &"clinch"
		if step == 45 and story != "grip":
			Input.action_press(move[0])
		_script(story, step)
		var soon := false
		for shot in shots:
			soon = soon or (shot >= step and shot <= step + WARM_FRAMES)
		RenderingServer.render_loop_enabled = soon
		await get_tree().process_frame
		if step in shots:
			await RenderingServer.frame_post_draw
			var file := "%s/clinch_%s%s_%03d.png" % [OUT, story, "_" + String(_arg.tag) if _arg.has("tag") else "", step]
			get_viewport().get_texture().get_image().save_png(file)
			print("%s  %s cage %d, red %s %s, blue %s %s, fence %.2f" % [file, g.state, g.cage, g.role_of(0), g.action_of(0),
					g.role_of(1), g.action_of(1), game.arena.bounds.distance_to_fence(game.blue.movement.x, game.blue.movement.z)])
	Input.action_release(move[0])
	get_tree().quit()


func _script(story: String, step: int) -> void:
	var r := game.red.commands
	var b := game.blue.commands
	match story:
		"press":
			if step == 170:
				r.strike = &"body_kick"
			if step == 230:
				r.strike = &"jab"
		"turn", "block":
			if step == 160:
				b.grapple = &"advance"
				b.grapple_dir = &"left"
			if story == "block" and step >= 178 and step < 200:
				Input.action_press(&"block")
				r.deny = &"left"
			elif story == "block" and step == 200:
				Input.action_release(&"block")
		"trip":
			if step == 160:
				r.grapple = &"takedown"
		"legs", "legs_block", "legs_elbow":
			if step == 160:
				r.grapple = &"takedown"
				r.grapple_dir = &"left"
			if story == "legs_block" and step >= 184 and step < 210:
				b.deny = &"left"
			if story == "legs_elbow" and (step == 184 or step == 210):
				b.strike = &"elbow"
		"ko", "ko_legs":
			# Knocked out of the clinch: by the one who presses, or from above at the legs.
			if story == "ko_legs" and step == 160:
				r.grapple = &"takedown"
				r.grapple_dir = &"left"
			var at := 190 if story == "ko_legs" else 170
			var hitter: Fighter = game.blue if story == "ko_legs" else game.red
			var victim: Fighter = game.red if story == "ko_legs" else game.blue
			if step == at:
				hitter.attributes = hitter.attributes.duplicate()
				hitter.attributes.punch_power = 400.0
				victim.combat.daze = DamageSystem.KO
				victim.combat.daze_delay = 2.0
				hitter.combat.stamina = 100.0
				hitter.commands.strike = &"elbow"
		"break":
			if step == 160:
				b.grapple = &"clinch"
		"grip":
			if step == 80:
				b.grapple = &"advance"
				b.grapple_dir = &"right"
