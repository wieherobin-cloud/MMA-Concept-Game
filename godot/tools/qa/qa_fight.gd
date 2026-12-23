extends Node
## Visual QA of a whole AI-vs-AI fight (not part of the game): runs scenes/main.tscn in demo
## mode (both fighters AI, Normal) and saves, to godot/build/qa/fight/:
##   - broadcast shots (the game camera) every BROADCAST_EVERY s;
##   - close-up bursts (a second camera in a SubViewport sharing the world, side-on at
##     fighter height) of BURST_LEN s at BURST_FPS every BURST_EVERY s;
##   - fight_log.txt: per close-up frame the sim state of both fighters (strike / phase,
##     last hit, grapple, down state), to match the pictures to what happened.
##   Godot.exe --path godot res://tools/qa/qa_fight.tscn -- --demo [--qa-len=60]

const OUT := "res://build/qa/fight"
const BROADCAST_EVERY := 2.0
const BURST_EVERY := 10.0
const BURST_LEN := 2.0
const BURST_FPS := 10.0

var game: Game
var _vp: SubViewport
var _cam: Camera3D
var _log: PackedStringArray = []
var _len := 60.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--qa-len="):
			_len = float(a.substr(9))
	var w := get_window()
	w.mode = Window.MODE_WINDOWED
	w.size = Vector2i(1280, 720)
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	_vp = SubViewport.new()
	_vp.size = Vector2i(960, 720)
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(_vp)
	_cam = Camera3D.new()
	_cam.fov = 40.0
	_vp.add_child(_cam)
	_cam.current = true
	await _run()
	var f := FileAccess.open(OUT.path_join("fight_log.txt"), FileAccess.WRITE)
	f.store_string("\n".join(_log) + "\n")
	f.close()
	get_tree().quit()


func _t() -> float:
	return Time.get_ticks_msec() / 1000.0


func _run() -> void:
	await get_tree().create_timer(1.0).timeout
	var t0 := _t()
	var next_b := 0.0
	var next_burst := 3.0
	var nb := 0
	while _t() - t0 < _len:
		var t := _t() - t0
		if t >= next_b:
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(
					ProjectSettings.globalize_path(OUT.path_join("b_%03d.png" % int(round(t)))))
			next_b += BROADCAST_EVERY
		if t >= next_burst:
			await _burst(nb, t0)
			nb += 1
			next_burst += BURST_EVERY
		await get_tree().process_frame


func _burst(n: int, t0: float) -> void:
	var frames := int(BURST_LEN * BURST_FPS)
	var t_start := _t()
	for i in frames:
		var due := t_start + i / BURST_FPS
		while _t() < due:
			await get_tree().process_frame
		_aim()
		await RenderingServer.frame_post_draw
		_vp.get_texture().get_image().save_png(
				ProjectSettings.globalize_path(OUT.path_join("c%d_%02d.png" % [n, i])))
		_log.append("c%d_%02d t %.2f | red %s | blue %s | grapple %s" % [n, i, _t() - t0,
				_desc(game.red), _desc(game.blue), game.combat.grapple.state])


## Side-on close-up: 2.6 m from the midpoint, perpendicular to the line between them.
func _aim() -> void:
	var a := game.red.global_position
	var b := game.blue.global_position
	var mid := (a + b) * 0.5
	var ab := b - a
	ab.y = 0.0
	if ab.length() < 0.05:
		ab = Vector3(1, 0, 0)
	var side := Vector3.UP.cross(ab.normalized())
	# The side facing the arena centre (stay inside the cage).
	if (mid + side).length() > (mid - side).length():
		side = -side
	_cam.global_position = mid + side * 2.6 + Vector3(0, 1.35, 0)
	_cam.look_at(mid + Vector3(0, 1.05, 0), Vector3.UP)


static func _desc(f: Fighter) -> String:
	var c := f.combat
	var s := ""
	if c.strike != &"":
		s += "strike %s %.2f " % [c.strike, c.elapsed]
	if c.last_hit_zone != &"" and c.last_hit_age < 0.6:
		s += "hit %s%s %.2f age %.2f " % [c.last_hit_zone, "(blk)" if c.last_hit_blocked else "", c.last_hit_strength, c.last_hit_age]
	if c.down_state != &"":
		s += "down %s " % c.down_state
	if c.body_hurt > 0.0:
		s += "bodyhurt "
	if c.stun > 0.0:
		s += "stun "
	if c.ko:
		s += "KO "
	var sk := f.visual.skeleton
	var fa := sk.global_transform * sk.get_bone_global_pose(f.visual.rig.b_foot[0]).origin
	var fb := sk.global_transform * sk.get_bone_global_pose(f.visual.rig.b_foot[1]).origin
	s += "feet %.2f v %.2f" % [Vector2(fa.x - fb.x, fa.z - fb.z).length(), Vector2(f.movement.vx, f.movement.vz).length()]
	return s
