extends Node
## Camera check on whole AI-vs-AI fights in the real game (not part of the game). The fights
## do not depend on the camera, so the same seeds give the same fight before and after a
## change of the camera or of the fighters' look.
##
## Numbers (no window, a 60 s fight takes a few seconds):
##   godot --headless --fixed-fps 60 --path godot res://tools/qa/qa_camera.tscn -- --demo
##       [--pairs=striker:striker,wrestler:bjj] [--seeds=1,2] [--len=60] [--csv=<file>]
## prints per situation (free, clinch, takedown, ground, down, finish): how much of the picture
## height a fighter fills, how close the bodies come to the edge of the picture, the heads under
## the HUD plates, how fast the camera moves and zooms, and body parts seen through the fence.
##
## Pictures of the same fights at the given simulation steps (needs a window or xvfb-run):
##   godot --fixed-fps 60 --path godot res://tools/qa/qa_camera.tscn -- --demo --shots=200,900
##       [--pairs=..] [--seeds=..] [--size=1600x900] [--quality=1] [--tag=before] [--nohud]
## writes build/qa/camera[_<tag>]_<pair>_<seed>_<step>.png
##
## The end of the fight: --weaken=<step> leaves the blue fighter almost no head health from that
## step on, so a knockout follows soon; --finish=0.5,2,4 takes pictures that many seconds of real
## time after it (..._end<seconds>.png).

const OUT := "res://build/qa"
const ASPECT := 16.0 / 9.0
## Frames drawn before a picture is taken (shadows, fog and temporal effects settle).
const WARM_FRAMES := 6
## Bottom of the HUD's fighter plates and the width they leave free (share of the picture).
const PLATE_BOTTOM := 0.148
const PLATE_INNER := 0.327
const SITUATIONS: Array[StringName] = [&"free", &"clinch", &"takedown", &"standup", &"ground", &"down", &"finish"]
## The report follows the camera for this long after the end of the fight (frames).
const FINISH_FRAMES := 330
## No knockout by then (steps): the pictures of the finish are left out.
const GIVE_UP := 7200

var game: Game
var _arg := {}
var _shots: Array[int] = []
var _finish: Array[int] = []  ## frames after the end of the fight
var _weaken := -1
var _pairs: Array[PackedStringArray] = []
var _seeds: Array[int] = []
var _len := 60.0
var _csv: FileAccess
var _stat := {}


class Stat:
	var size: PackedFloat32Array = []
	var margin: PackedFloat32Array = []
	var top: PackedFloat32Array = []
	var bottom: PackedFloat32Array = []
	var side: PackedFloat32Array = []
	var move: PackedFloat32Array = []
	var zoom: PackedFloat32Array = []
	var out := 0
	var plate := 0
	var fence := 0
	var near := INF
	var worst := INF
	var worst_what := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 1000  # after the game has moved fighters and camera
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=")
		_arg[kv[0]] = kv[1] if kv.size() > 1 else "1"
	for p in String(_arg.get("pairs", "striker:striker")).split(","):
		_pairs.append(p.split(":"))
	for s in String(_arg.get("seeds", "1")).split(","):
		_seeds.append(int(s))
	for s in String(_arg.get("shots", "")).split(",", false):
		_shots.append(int(s))
	for s in String(_arg.get("finish", "")).split(",", false):
		_finish.append(roundi(float(s) * 60.0))
	_weaken = int(_arg.get("weaken", "-1"))
	_len = float(_arg.get("len", "60"))
	for s in SITUATIONS:
		_stat[s] = Stat.new()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	if _pictures():
		var size := String(_arg.get("size", "1600x900")).split("x")
		var w := get_window()
		w.mode = Window.MODE_WINDOWED
		w.size = Vector2i(int(size[0]), int(size[1]))
	if _arg.has("csv"):
		_csv = FileAccess.open(String(_arg.csv), FileAccess.WRITE)
		_csv.store_line("pair,seed,step,situation,sep,size,top,bottom,side,dist,height,fov,move,zoom,mid_r,outward,oblique,fence,ax,az,bx,bz,cx,cz")
	game = (load("res://scenes/main.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	game.camera.use_wall_clock = false
	if _arg.has("quality"):
		GameSettings.set_quality(int(_arg.quality), false)
	game.hud.set_debug_ui(false)
	if _arg.has("nohud"):
		game.hud.visible = false
	_run()


func _run() -> void:
	for pair in _pairs:
		for s in _seeds:
			await _fight(pair, s)
	if not _pictures():
		_report()
	if _csv:
		_csv.close()
	get_tree().quit()


func _pictures() -> bool:
	return not (_shots.is_empty() and _finish.is_empty())


func _fight(pair: PackedStringArray, fight_seed: int) -> void:
	game._fight_seed = fight_seed - 1  # reset_fight() steps it to the seed
	game.set_fighters(StringName(pair[0]), StringName(pair[1]))
	_draw_3d(false)
	var prev_pos := Vector3.ZERO
	var prev_scale := 0.0
	var step := -1
	var fin := 0
	while true:
		await get_tree().process_frame
		# One process frame is one simulation step (--fixed-fps 60).
		if game.camera.finish_active():
			fin += 1
			_finish_clock(fin)
		else:
			step += 1
		if step == _weaken:
			game.blue.health.head = 1.0
		if not _pictures():
			if step < 2:
				continue  # the bodies of the new fight are not posed yet
			var r := _measure(pair, fight_seed, step, prev_pos, prev_scale)
			prev_pos = r[0]
			prev_scale = r[1]
			if fin >= FINISH_FRAMES or (fin == 0 and step >= int(_len * 60.0)):
				break
			continue
		var name := "%s_%s_%d" % [pair[0], pair[1], fight_seed]
		if fin == 0 and _shots.has(step):
			await _picture("%s_%d" % [name, step])
		if fin > 0 and _finish.has(fin):
			await _picture("%s_end%.1f" % [name, fin / 60.0])
		if step >= GIVE_UP or ((_shots.is_empty() or step >= _shots.max()) and (_finish.is_empty() or fin >= _finish.max())):
			break
		var warm := false
		for k in range(1, WARM_FRAMES + 1):
			warm = warm or (fin == 0 and _shots.has(step + k)) or (fin > 0 and _finish.has(fin + k))
		_draw_3d(warm)


## The game times the slow motion of the finish by the wall clock; here a frame is 1/60 s,
## however long it takes. No rematch.
func _finish_clock(fin: int) -> void:
	var now := Time.get_ticks_usec()
	var start := now - int(fin / 60.0 * 1e6)
	if game._slowmo_start_us >= 0:
		game._slowmo_start_us = start
	if game._result_at_us >= 0:
		game._result_at_us = start + int(Game.RESULT_DELAY * 1e6)
	game._demo_rematch_us = -1


## Between the pictures the 3D view stays off, so the steps run as fast as without a window.
func _draw_3d(on: bool) -> void:
	get_viewport().disable_3d = _pictures() and not on


func _picture(what: String) -> void:
	await RenderingServer.frame_post_draw
	var tag := "camera_%s" % _arg.tag if _arg.has("tag") else "camera"
	var path := ProjectSettings.globalize_path(OUT.path_join("%s_%s.png" % [tag, what]))
	get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path, "  (%.1f s)" % (Time.get_ticks_msec() / 1000.0))


## World points of the drawn body [position, radius]: head top and chin, fists, elbows, knees,
## ankles, toes, pelvis.
static func body(f: Fighter) -> Array:
	var r := f.visual.rig
	var xf := f.visual.global_transform * f.visual.model.transform
	var rest := r.rest_g[r.b_head].origin
	var k := f.height_scale
	var out: Array = [
		[xf * (r.head_pos + r.head_basis * (Vector3(0.0, 1.735, 0.0) - rest)), 0.085 * k, &"head"],
		[xf * (r.head_pos + r.head_basis * (Vector3(0.0, 1.63, 0.05) - rest)), 0.05 * k, &"chin"],
		[xf * r.pelvis_pos, 0.13 * k, &"pelvis"],
	]
	for s in 2:
		out.append([xf * r.fist_pos[s], 0.065 * k, &"fist"])
		out.append([xf * r.elbow_pos[s], 0.05 * k, &"elbow"])
		out.append([xf * r.knee_pos[s], 0.065 * k, &"knee"])
		out.append([xf * r.ankle_pos[s], 0.05 * k, &"ankle"])
		out.append([xf * r.toe_pos[s], 0.03 * k, &"toe"])
	return out


func _situation() -> StringName:
	if game.camera.finish_active():
		return &"finish"
	var g := game.combat.grapple.state
	if g == &"clinch" or g == &"takedown" or g == &"standup":
		return g
	if g != &"":
		return &"ground"
	for f: Fighter in [game.red, game.blue]:
		if f.combat.down_state != &"":
			return &"down"
	return &"free"


## Measures the picture of this frame; returns [camera position, scale] for the next one.
func _measure(pair: PackedStringArray, fight_seed: int, step: int, prev_pos: Vector3, prev_scale: float) -> Array:
	var cam := game.camera
	var sit := _situation()
	var st: Stat = _stat[sit]
	var inv := cam.global_transform.affine_inverse()
	var tv := tan(deg_to_rad(cam.fov) * 0.5)
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	var sizes := 0.0
	var worst := INF
	var worst_what := ""
	var plate := false
	var fence := 0
	for f: Fighter in [game.red, game.blue]:
		var flo := INF
		var fhi := -INF
		for p: Array in body(f):
			var c := inv * (p[0] as Vector3)
			var d := maxf(-c.z, 0.05)
			var rad: float = float(p[1]) / d / tv * 0.5
			var x := 0.5 + 0.5 * c.x / d / (tv * ASPECT)
			var y := 0.5 - 0.5 * c.y / d / tv
			var rx := rad / ASPECT
			lo = Vector2(minf(lo.x, x - rx), minf(lo.y, y - rad))
			hi = Vector2(maxf(hi.x, x + rx), maxf(hi.y, y + rad))
			flo = minf(flo, y - rad)
			fhi = maxf(fhi, y + rad)
			var m := minf(minf(x - rx, 1.0 - x - rx), minf(y - rad, 1.0 - y - rad))
			if m < worst:
				worst = m
				worst_what = "%s %s:%s seed %d step %d (%s %.2f, %.2f)" % [f.corner, pair[0], pair[1], fight_seed, step, p[2], x, y]
			if p[2] == &"head" and y - rad < PLATE_BOTTOM and absf(x - 0.5) > 0.5 - PLATE_INNER:
				plate = true
			st.near = minf(st.near, d - float(p[1]))
			if _through_fence(cam.global_position, p[0]):
				fence += 1
		sizes += (fhi - flo) * 0.5
	st.size.append(sizes)
	st.top.append(lo.y)
	st.bottom.append(1.0 - hi.y)
	st.side.append(minf(lo.x, 1.0 - hi.x))
	st.margin.append(worst)
	st.out += 1 if worst < 0.0 else 0
	st.plate += 1 if plate else 0
	st.fence += 1 if fence > 0 else 0
	if worst < st.worst:
		st.worst = worst
		st.worst_what = worst_what
	var pos := cam.base_position()
	var mid := (game.red.position + game.blue.position) * 0.5 + Vector3(0.0, 1.0, 0.0)
	var picture := 1.0 / (tv * maxf(0.1, pos.distance_to(mid)))
	var move := 0.0
	var zoom := 0.0
	if prev_scale > 0.0:
		move = pos.distance_to(prev_pos) * 60.0
		zoom = absf(log(picture / prev_scale)) * 60.0
		st.move.append(move)
		st.zoom.append(zoom)
	if _csv:
		var line := game.blue.position - game.red.position
		var to_cam := Vector3(pos.x - mid.x, 0.0, pos.z - mid.z).normalized()
		var mid_r := Vector2(mid.x, mid.z).length()
		# How far the fight is out on the camera's side, and the angle off the profile view.
		var outward := (to_cam.x * mid.x + to_cam.z * mid.z) / maxf(mid_r, 0.01)
		var oblique := rad_to_deg(asin(clampf(absf(to_cam.dot(line.normalized())), 0.0, 1.0)))
		_csv.store_line("%s:%s,%d,%d,%s,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.3f,%.3f,%.2f,%.2f,%.0f,%d,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f" % [pair[0], pair[1],
				fight_seed, step, sit, line.length(), sizes, lo.y, 1.0 - hi.y, minf(lo.x, 1.0 - hi.x), pos.distance_to(mid),
				pos.y, cam.fov, move, zoom, mid_r, outward, oblique, fence,
				game.red.position.x, game.red.position.z, game.blue.position.x, game.blue.position.z, pos.x, pos.z])
	return [pos, picture]


## The line from the camera to p crosses the fence below its top (the camera is outside).
static func _through_fence(c: Vector3, p: Vector3) -> bool:
	const R := Arena.CAGE_INRADIUS
	if CameraController._oct_r(c.x, c.z) <= R or CameraController._oct_r(p.x, p.z) >= R:
		return false
	var lo := 0.0
	var hi := 1.0
	for k in 12:
		var t := (lo + hi) * 0.5
		var q := c.lerp(p, t)
		if CameraController._oct_r(q.x, q.z) > R:
			lo = t
		else:
			hi = t
	return c.lerp(p, hi).y < Arena.FENCE_HEIGHT


static func _pct(a: PackedFloat32Array, q: float) -> float:
	if a.is_empty():
		return NAN
	var s := a.duplicate()
	s.sort()
	return s[clampi(int(q * (s.size() - 1)), 0, s.size() - 1)]


static func _mean(a: PackedFloat32Array) -> float:
	var t := 0.0
	for v in a:
		t += v
	return t / maxf(1.0, a.size())


func _report() -> void:
	print("situation  seconds | fighter height mean  p10  p90 | free at the edge: top p5  bottom p5  side p5  worst | out %  plate %  fence % | camera m/s p50 p99 max | zoom %/s p50 p99 max | nearest m")
	for s in SITUATIONS:
		var st: Stat = _stat[s]
		var n := st.size.size()
		if n == 0:
			continue
		print("%-9s %8.1f | %19.3f %4.2f %4.2f | %24.3f %10.3f %8.3f %6.3f | %5.2f %8.2f %8.2f | %14.2f %4.2f %4.2f | %13.0f %3.0f %3.0f | %6.2f" % [
			s, n / 60.0, _mean(st.size), _pct(st.size, 0.1), _pct(st.size, 0.9),
			_pct(st.top, 0.05), _pct(st.bottom, 0.05), _pct(st.side, 0.05), st.worst,
			100.0 * st.out / n, 100.0 * st.plate / n, 100.0 * st.fence / n,
			_pct(st.move, 0.5), _pct(st.move, 0.99), _pct(st.move, 1.0),
			_pct(st.zoom, 0.5) * 100.0, _pct(st.zoom, 0.99) * 100.0, _pct(st.zoom, 1.0) * 100.0, st.near])
		print("          closest to the edge: ", st.worst_what)
