extends TestCase
## CameraController: free framing, grapple framing, cage bounds, smoothness, input basis
## stability and the finish cinematic. Drives update_camera()/set_grapple() at 60 fps.

const DT := 1.0 / 60.0
const MAX_STEP := 0.15  ## m per frame (9 m/s) for the camera body
const MAX_LOOK_STEP := 0.12  ## m per frame for the look point
const ASPECT := 16.0 / 9.0

var _cam: CameraController


func _make() -> CameraController:
	var cam := CameraController.new()
	cam.handheld = false
	cam.use_wall_clock = false
	_cam = cam
	return cam


func _done() -> void:
	Engine.time_scale = 1.0
	if _cam:
		_cam.free()
		_cam = null


## [top, bottom] root positions for a grapple state (docs/phase5_grappling.md section 4).
static func _layout(state: StringName, anchor: Vector3, psi: float) -> Array[Vector3]:
	var f := Vector3(sin(psi), 0.0, cos(psi))
	var l := Vector3(cos(psi), 0.0, -sin(psi))
	var fwd := 0.0
	var lat := 0.0
	match state:
		&"clinch":
			fwd = 0.6
		&"takedown":
			fwd = 0.35
		&"guard":
			fwd = 0.5
		&"half_guard":
			fwd = 0.35
			lat = 0.1
		&"side_control":
			fwd = -0.3
			lat = 0.45
		&"mount":
			fwd = -0.05
		&"back":
			fwd = -0.3
		&"standup":
			fwd = 0.6
	return [anchor + f * fwd + l * lat, anchor]


## True when p is inside the camera's view (with a small margin).
func _in_view(cam: CameraController, p: Vector3, margin: float = 0.9) -> bool:
	var local := cam.transform.affine_inverse() * p
	if local.z >= -0.1:
		return false
	var tv := tan(deg_to_rad(cam.fov) * 0.5) * margin
	return absf(local.y / -local.z) < tv and absf(local.x / -local.z) < tv * ASPECT


func _check_frame(cam: CameraController, prev_pos: Vector3, prev_look: Vector3, tag: String) -> bool:
	var p := cam.base_position()
	var ok := true
	ok = assert_lt(p.distance_to(prev_pos), MAX_STEP, "camera step %s" % tag) and ok
	ok = assert_lt(cam.base_look().distance_to(prev_look), MAX_LOOK_STEP, "look step %s" % tag) and ok
	ok = assert_ge(p.y, CameraController.min_height_at(p.x, p.z) - 1e-4, "above fence/mat %s at %s" % [tag, p]) and ok
	ok = assert_le(Vector2(p.x, p.z).length(), CameraController.MAX_RADIUS_FROM_CENTRE + 1e-3, "inside the hall %s" % tag) and ok
	return ok


## Walks the whole grapple ladder at one anchor; checks every frame and the settled shots.
func _run_ladder(anchor: Vector3, psi: float) -> void:
	var cam := _make()
	var a := anchor + Vector3(-1.5, 0, 0)
	var b := anchor + Vector3(1.5, 0, 0)
	for i in 60:
		cam.set_grapple(&"", Vector3.ZERO, Vector3.ZERO)
		cam.update_camera(DT, a, b)
	var states: Array[StringName] = [&"clinch", &"takedown", &"guard", &"half_guard", &"side_control", &"mount", &"back", &"guard", &"standup", &""]
	var tag := "anchor %s psi %.2f" % [anchor, psi]
	var failed := false
	# Fighters ease into each layout like GrappleSystem (LAYOUT_RATE 10/s).
	var top := b
	var bot := a
	var k := 1.0 - exp(-10.0 * DT)
	for st in states:
		var tb := _layout(st, anchor, psi)
		if st == &"":
			tb = [anchor + Vector3(-1.4, 0, 0.3), anchor + Vector3(1.4, 0, -0.3)]
		for i in 90:
			var prev_pos := cam.base_position()
			var prev_look := cam.base_look()
			top = top.lerp(tb[0], k)
			bot = bot.lerp(tb[1], k)
			cam.set_grapple(st, top, bot, psi)
			cam.update_camera(DT, top, bot)
			if not failed and not _check_frame(cam, prev_pos, prev_look, "%s %s f%d" % [tag, st, i]):
				failed = true
		# Settled: both fighters in frame.
		var ground := st != &"" and st != &"clinch" and st != &"standup"
		var y := 0.3 if ground else 1.0
		if ground and st != &"back" and st != &"takedown":
			var f := Vector3(sin(psi), 0.0, cos(psi))
			var head := tb[1] - f * 0.75 + Vector3(0, 0.15, 0)
			var feet := tb[1] + f * 0.9 + Vector3(0, 0.1, 0)
			assert_true(_in_view(cam, head), "bottom head in view %s %s" % [tag, st])
			assert_true(_in_view(cam, feet), "bottom feet in view %s %s" % [tag, st])
		for p: Vector3 in tb:
			assert_true(_in_view(cam, p + Vector3(0, y, 0)), "fighter in view %s %s" % [tag, st])
	_done()


func test_ladder_centre() -> void:
	_run_ladder(Vector3.ZERO, PI / 2.0)


func test_ladder_near_fence_various_angles() -> void:
	for k in 6:
		var ang := k * TAU / 6.0 + 0.2
		_run_ladder(Vector3(sin(ang), 0.0, cos(ang)) * 3.5, ang + 1.3 * k)


func test_free_framing_points_at_fighters() -> void:
	var cam := _make()
	var a := Vector3(-1.0, 0, 0.5)
	var b := Vector3(1.0, 0, 0.5)
	for i in 120:
		cam.update_camera(DT, a, b)
	var fwd := -cam.transform.basis.z
	var to_mid := ((a + b) * 0.5 + Vector3(0, CameraController.LOOK_HEIGHT, 0) - cam.position).normalized()
	assert_gt(fwd.dot(to_mid), 0.999, "looks at the fight centre")
	# Profile view: camera roughly perpendicular to the fighter line.
	var off := cam.position - (a + b) * 0.5
	assert_lt(absf(Vector2(off.x, off.z).normalized().dot(Vector2(1, 0))), 0.05, "perpendicular")
	assert_true(_in_view(cam, a + Vector3(0, 1.8, 0)) and _in_view(cam, b + Vector3(0, 0.1, 0)), "head to feet")
	_done()


## In the stand-up a fighter fills about half of the picture height, both are in the picture from
## head to toe, also when one stands nearer to the camera, and the heads are below the HUD plates.
func test_free_shot_is_close_and_fits_both() -> void:
	for sep: float in [0.8, 1.4, 2.0, 2.9]:
		for turn: float in [0.0, 0.5, 1.0, PI / 2.0]:
			var cam := _make()
			var a := Vector3(-0.5 * sep, 0, 0)
			var b := Vector3(0.5 * sep, 0, 0)
			for i in 60:
				cam.update_camera(DT, a, b)
			var tag := "%.1f m apart, turned by %.1f" % [sep, turn]
			var tall := _screen(cam, Vector3(0, 0, 0)).y - _screen(cam, Vector3(0, 1.8, 0)).y
			if sep <= 2.0:
				assert_gt(tall, 0.5, "size of a fighter, %s" % tag)
			# They turn faster than the camera can follow (0.4 s, at most 3.5 m/s on their feet).
			var frames := maxf(24.0, turn * sep * 0.5 / 3.5 * 60.0)
			for i in 120:
				var ang := turn * minf(1.0, i / frames)
				var half := Vector3(cos(ang), 0, sin(ang)) * 0.5 * sep
				cam.update_camera(DT, -half, half)
				for p: Vector3 in [-half, half]:
					var feet := _screen(cam, p + Vector3(0, 0.02, 0))
					var head := _screen(cam, p + Vector3(0, 1.82, 0))
					if not assert_true(_on_screen(feet, 0.0) and _on_screen(head, 0.0), "in the picture, %s, f%d: head %s feet %s" % [tag, i, head, feet]):
						_done()
						return
			_done()


## Small turns of the fighters do not move the camera, large ones do.
func test_small_turns_leave_the_camera_still() -> void:
	var cam := _make()
	for i in 60:
		cam.update_camera(DT, Vector3(-0.8, 0, 0), Vector3(0.8, 0, 0))
	var start := cam.base_position()
	var most := 0.0
	for i in 240:
		var ang := 0.1 * sin(i * DT * 4.0)
		var half := Vector3(cos(ang), 0, sin(ang)) * 0.8
		cam.update_camera(DT, -half, half)
		most = maxf(most, cam.base_position().distance_to(start))
	assert_lt(most, 0.12, "sways with small turns by at most this much")
	var half := Vector3(cos(0.9), 0, sin(0.9)) * 0.8
	for i in 240:
		cam.update_camera(DT, -half, half)
	assert_gt(cam.base_position().distance_to(start), 3.0, "follows a large turn")
	_done()


## The zoom of a heavy hit is short and eases in.
func test_hit_zoom_is_gentle() -> void:
	var cam := _make()
	var a := Vector3(-0.8, 0, 0)
	var b := Vector3(0.8, 0, 0)
	for i in 120:
		cam.update_camera(DT, a, b)
	var fov0 := cam.fov
	cam.punch(1.0)
	var prev := cam.fov
	var least := cam.fov
	for i in 90:
		cam.update_camera(DT, a, b)
		assert_lt(absf(cam.fov - prev), fov0 * 0.02, "zoom step f%d" % i)
		prev = cam.fov
		least = minf(least, cam.fov)
	assert_lt(least, fov0 * 0.985, "a heavy hit is felt")
	assert_gt(least, fov0 * 0.94, "but it is a small zoom")
	assert_near(cam.fov, fov0, fov0 * 0.005, "back after 1.5 s")
	_done()


func test_zoom_follows_distance_smoothly() -> void:
	var cam := _make()
	var a := Vector3(-0.8, 0, 0)
	var b := Vector3(0.8, 0, 0)
	for i in 120:
		cam.update_camera(DT, a, b)
	var near_d := Vector2(cam.base_position().x, cam.base_position().z).length()
	b = Vector3(3.5, 0, 0)
	var prev := near_d
	var max_step := 0.0
	for i in 180:
		cam.update_camera(DT, a, b)
		var d := cam.base_position().distance_to((a + b) * 0.5)
		max_step = maxf(max_step, absf(d - prev)) if i > 0 else 0.0
		prev = d
	assert_gt(prev, near_d + 1.0, "pulls back when the fighters separate")
	assert_lt(max_step, 0.06, "zoom eases (no jump)")
	_done()


func test_ground_shot_sees_past_top_fighter() -> void:
	var psi := 0.4
	var f := Vector3(sin(psi), 0.0, cos(psi))
	var l := Vector3(cos(psi), 0.0, -sin(psi))
	for st: StringName in [&"guard", &"mount", &"side_control"]:
		var cam := _make()
		var tb := _layout(st, Vector3.ZERO, psi)
		for i in 120:
			cam.set_grapple(st, tb[0], tb[1], psi)
			cam.update_camera(DT, tb[0], tb[1])
		var off := cam.base_position() - tb[1]
		off.y = 0.0
		off = off.normalized()
		if st != &"side_control":
			assert_gt(off.dot(-f), 0.3, "%s: camera on the bottom fighter's head side" % st)
		assert_lt(cam.base_position().y, 2.9, "%s: lower than the free shot" % st)
		if st == &"side_control":
			assert_lt(off.dot(l), -0.3, "side control: camera opposite the top fighter")
		_done()


func test_back_control_front_angle() -> void:
	var cam := _make()
	var psi := -1.1
	var f := Vector3(sin(psi), 0.0, cos(psi))
	var tb := _layout(&"back", Vector3(0.5, 0, -0.5), psi)
	for i in 120:
		cam.set_grapple(&"back", tb[0], tb[1], psi)
		cam.update_camera(DT, tb[0], tb[1])
	var off := cam.base_position() - tb[1]
	off.y = 0.0
	assert_gt(off.normalized().dot(f), 0.75, "front of both seated fighters")
	# Choke arm around the bottom's neck (~0.85 m high) and both heads in frame.
	assert_true(_in_view(cam, tb[1] + Vector3(0, 0.85, 0)), "neck / choke arm in view")
	assert_true(_in_view(cam, tb[0] + Vector3(0, 0.95, 0)), "top head in view")
	_done()


func test_sight_line_clears_fence() -> void:
	# Fight against the fence: camera outside the cage must look over the fence top.
	var cam := _make()
	var tb := _layout(&"guard", Vector3(3.3, 0, 0.6), 0.0)
	for i in 150:
		cam.set_grapple(&"guard", tb[0], tb[1], 0.0)
		cam.update_camera(DT, tb[0], tb[1])
	var p := cam.base_position()
	var lk := cam.base_look()
	var outside := CameraController._oct_r(p.x, p.z) > CameraController.CAGE_INRADIUS
	if outside:
		for k in 101:
			var q := p.lerp(lk, k / 100.0)
			if absf(CameraController._oct_r(q.x, q.z) - CameraController.CAGE_INRADIUS) < 0.05:
				assert_gt(q.y, CameraController.FENCE_HEIGHT, "sight line above the fence at %s" % q)
	_done()


func test_ground_basis_frozen_while_grounded() -> void:
	var cam := _make()
	var a := Vector3(-0.4, 0, 0)
	var b := Vector3(0.4, 0, 0)
	for i in 60:
		cam.set_grapple(&"clinch", b, a, -PI / 2.0)
		cam.update_camera(DT, a, b)
	var b0 := cam.ground_basis().duplicate()
	var psi := -PI / 2.0
	for st: StringName in [&"takedown", &"guard", &"side_control", &"mount", &"back"]:
		var tb := _layout(st, Vector3.ZERO, psi)
		for i in 60:
			cam.set_grapple(st, tb[0], tb[1], psi)
			cam.update_camera(DT, tb[0], tb[1])
			var bb := cam.ground_basis()
			for k in 4:
				assert_near(bb[k], b0[k], 1e-6, "basis frozen in %s" % st)
	# Back up: the basis blends to the live camera basis without a jump.
	var prev := cam.ground_basis().duplicate()
	var max_turn := 0.0
	for i in 240:
		cam.set_grapple(&"" if i > 30 else &"standup", a, b)
		cam.update_camera(DT, a, b)
		var bb := cam.ground_basis()
		max_turn = maxf(max_turn, absf(wrapf(atan2(bb[2], bb[3]) - atan2(prev[2], prev[3]), -PI, PI)))
		prev = bb.duplicate()
	assert_lt(max_turn, 0.08, "basis turns smoothly after standing up")
	var live := cam.base_look() - cam.base_position()
	var bb2 := cam.ground_basis()
	assert_gt(Vector2(bb2[2], bb2[3]).dot(Vector2(live.x, live.z).normalized()), 0.995, "basis back to live")
	var r := Vector2(bb2[0], bb2[1])
	var fw := Vector2(bb2[2], bb2[3])
	assert_near(r.dot(fw), 0.0, 1e-5, "orthonormal")
	_done()


func test_finish_push_in_real_time() -> void:
	var cam := _make()
	var winner := Vector3(-0.6, 0, 0)
	var loser := Vector3(0.7, 0, 0.2)
	for i in 60:
		cam.update_camera(DT, winner, loser)
	var d0 := cam.base_position().distance_to(cam.base_look())
	cam.play_finish(&"ko", winner, loser)
	Engine.time_scale = 0.3
	var prev_pos := cam.base_position()
	var prev_look := cam.base_look()
	var failed := false
	var closest := INF
	for i in 150:  # 2.5 s of real time, fed with scaled deltas
		cam.update_camera(DT * Engine.time_scale, winner, loser)
		closest = minf(closest, cam.base_position().distance_to(cam.base_look()))
		if not failed and not _check_frame(cam, prev_pos, prev_look, "finish f%d" % i):
			failed = true
		prev_pos = cam.base_position()
		prev_look = cam.base_look()
	assert_near(cam.finish_time(), 2.5 - DT, 0.02, "finish runs on real time")
	assert_lt(closest, d0 - 0.4, "pushes in")
	assert_true(_in_view(cam, loser + Vector3(0, 0.3, 0)) and _in_view(cam, winner + Vector3(0, 1.2, 0)), "both in frame")
	assert_true(cam.finish_active())
	cam.reset()
	assert_false(cam.finish_active(), "reset cancels the finish")
	_done()


func test_submission_finish_from_back() -> void:
	var cam := _make()
	var psi := 0.9
	var tb := _layout(&"back", Vector3(-1.0, 0, 1.0), psi)
	for i in 90:
		cam.set_grapple(&"back", tb[0], tb[1], psi)
		cam.update_camera(DT, tb[0], tb[1])
	cam.play_finish(&"submission", tb[0], tb[1])
	Engine.time_scale = 0.3
	var prev_pos := cam.base_position()
	var prev_look := cam.base_look()
	var failed := false
	for i in 170:
		cam.set_grapple(&"back", tb[0], tb[1], psi)
		cam.update_camera(DT * Engine.time_scale, tb[0], tb[1])
		if not failed and not _check_frame(cam, prev_pos, prev_look, "sub f%d" % i):
			failed = true
		prev_pos = cam.base_position()
		prev_look = cam.base_look()
	assert_true(_in_view(cam, tb[1] + Vector3(0, 0.85, 0)), "choke in frame")
	for q in _ground_points(&"back", tb, psi):
		assert_true(_on_screen(_screen(cam, q), 0.05), "sub finish: in frame %s -> %s" % [q, _screen(cam, q)])
	_done()


## The winner lets go, stands up behind the loser and raises his arms: the shot follows him.
func test_submission_finish_opens_up_for_the_standing_winner() -> void:
	for at: Vector3 in [Vector3(-1.0, 0, 1.0), Vector3(2.6, 0, -1.8), Vector3(0, 0, -3.3)]:
		for psi: float in [0.9, -2.2]:
			var cam := _make()
			var tb := _layout(&"back", at, psi)
			for i in 90:
				cam.set_grapple(&"back", tb[0], tb[1], psi)
				cam.update_camera(DT, tb[0], tb[1])
			cam.play_finish(&"submission", tb[0], tb[1])
			# Seated for 1.5 s, 1.3 s to get up, then on his feet 1 m behind the loser.
			var stand := tb[1] - Vector3(sin(psi), 0.0, cos(psi)) * GrappleData.POST_FIGHT_DISTANCE
			var prev_pos := cam.base_position()
			var prev_look := cam.base_look()
			var ok := true
			for i in 300:
				var t := i * DT
				var u := clampf((t - 1.5) / GrappleData.POST_FIGHT_STANDUP_TIME, 0.0, 1.0)
				var w := tb[0].lerp(stand, u)
				cam.set_grapple(&"back" if t < 1.5 else (&"standup" if u < 1.0 else &""), w, tb[1], psi)
				cam.update_camera(DT, w, tb[1])
				ok = ok and _check_frame(cam, prev_pos, prev_look, "sub stand f%d" % i)
				prev_pos = cam.base_position()
				prev_look = cam.base_look()
				# His head is in the picture all the way up.
				var head := w + Vector3(0, lerpf(0.95, 1.85, u), 0)
				ok = ok and assert_head(cam, head, "%s %.1f t %.2f" % [at, psi, t])
				if not ok:
					break
			assert_true(_on_screen(_screen(cam, stand + Vector3(0, 2.2, 0)), 0.02), "raised arms in frame")
			assert_true(_on_screen(_screen(cam, tb[1] + Vector3(0, 0.2, 0)), 0.02), "loser in frame")
			_done()


func assert_head(cam: CameraController, head: Vector3, what: String) -> bool:
	var s := _screen(cam, head)
	var ok := _on_screen(s, 0.02)
	assert_true(ok, "winner's head in frame, %s -> %s" % [what, s])
	return ok


func test_handheld_drift_is_subtle() -> void:
	var cam := _make()
	cam.handheld = true
	var a := Vector3(-1.0, 0, 0)
	var b := Vector3(1.0, 0, 0)
	var max_off := 0.0
	var prev := Vector3.ZERO
	var max_step := 0.0
	for i in 600:
		cam.update_camera(DT, a, b)
		var off := cam.position.distance_to(cam.base_position())
		max_off = maxf(max_off, off)
		if i > 0:
			max_step = maxf(max_step, cam.position.distance_to(prev))
		prev = cam.position
	assert_gt(max_off, 0.005, "there is some drift")
	assert_lt(max_off, 0.05, "drift stays small")
	assert_lt(max_step, 0.01, "drift is slow")
	_done()


## Normalised screen position (0..1, y down) of p, assuming a 16:9 view. INF when behind.
func _screen(cam: CameraController, p: Vector3) -> Vector2:
	var local := cam.transform.affine_inverse() * p
	if local.z >= -0.05:
		return Vector2.INF
	var tv := tan(deg_to_rad(cam.fov) * 0.5)
	return Vector2(0.5 + 0.5 * (local.x / -local.z) / (tv * ASPECT), 0.5 - 0.5 * (local.y / -local.z) / tv)


func _on_screen(s: Vector2, m: float) -> bool:
	return s.x >= m and s.x <= 1.0 - m and s.y >= m and s.y <= 1.0 - m


## Body sample points of a lying / seated bottom fighter and the top fighter.
static func _ground_points(st: StringName, tb: Array[Vector3], psi: float) -> Array[Vector3]:
	var f := Vector3(sin(psi), 0.0, cos(psi))
	var pts: Array[Vector3] = []
	if st == &"back":
		pts.append(tb[1] + Vector3(0, 0.95, 0))  # bottom head
		pts.append(tb[1] + f * 0.95 + Vector3(0, 0.08, 0))  # bottom feet (legs forward)
		pts.append(tb[0] + Vector3(0, 1.0, 0))  # top head
		pts.append(tb[0] + Vector3(0, 0.05, 0))
	else:
		pts.append(tb[1] - f * 0.75 + Vector3(0, 0.15, 0))  # bottom head
		pts.append(tb[1] + f * 0.9 + Vector3(0, 0.1, 0))  # bottom feet
		pts.append(tb[0] + Vector3(0, 0.7, 0))  # top torso
		pts.append(tb[0] + Vector3(0, 0.05, 0))
	return pts


func test_ground_shots_at_fence_stay_inside_cage() -> void:
	var states: Array[StringName] = [&"guard", &"half_guard", &"side_control", &"mount", &"back"]
	for k in 8:
		var dir_ang := k * TAU / 8.0 + 0.15
		var anchor := Vector3(sin(dir_ang), 0.0, cos(dir_ang)) * 3.5  # GrappleSystem clamps to 4.6 - 1.1
		for j in 3:
			var psi := dir_ang + j * 2.1 + 0.4
			for st in states:
				var cam := _make()
				var tb := _layout(st, anchor, psi)
				for i in 150:
					cam.set_grapple(st, tb[0], tb[1], psi)
					cam.update_camera(DT, tb[0], tb[1])
				var p := cam.base_position()
				var tag := "%s anchor %s psi %.2f" % [st, anchor, psi]
				assert_le(CameraController._oct_r(p.x, p.z), CameraController.INSIDE_RADIUS + 0.05, "camera inside the cage: %s cam %s" % [tag, p])
				for q in _ground_points(st, tb, psi):
					assert_true(_on_screen(_screen(cam, q), 0.03), "in frame: %s point %s" % [tag, q])
				_done()


func test_back_shot_composition() -> void:
	for psi: float in [0.3, 2.0, -2.4]:
		var cam := _make()
		var tb := _layout(&"back", Vector3(0.4, 0, -0.3), psi)
		for i in 120:
			cam.set_grapple(&"back", tb[0], tb[1], psi)
			cam.update_camera(DT, tb[0], tb[1])
		var lo := 1.0
		var hi := 0.0
		for q in _ground_points(&"back", tb, psi):
			var s := _screen(cam, q)
			assert_true(_on_screen(s, 0.08), "back: point well inside the frame %s -> %s" % [q, s])
			lo = minf(lo, s.y)
			hi = maxf(hi, s.y)
		assert_gt(hi, 0.0, "projected")
		assert_near((lo + hi) * 0.5, 0.5, 0.1, "back: bodies vertically centred (%.2f..%.2f)" % [lo, hi])
		assert_gt(hi - lo, 0.35, "back: fills the frame")
		_done()


## Standing winner + downed loser; all points stay in frame through and after the finish.
func _check_ko(at: Vector3, line_ang: float) -> void:
	var cam := _make()
	var dir := Vector3(sin(line_ang), 0.0, cos(line_ang))
	var winner := at - dir * 0.6
	var loser := at + dir * 0.6
	for i in 60:
		cam.update_camera(DT, winner, loser)
	var d0 := cam.base_position().distance_to(cam.base_look()) * tan(deg_to_rad(cam.fov) * 0.5)
	cam.play_finish(&"ko", winner, loser)
	Engine.time_scale = 0.3
	# The loser falls: his root slides back and he lies along the line.
	var pts: Array[Vector3] = []
	var t := 0.0
	var tag := "ko at %s" % at
	var prev_pos := cam.base_position()
	var prev_look := cam.base_look()
	var failed := false
	for i in 300:  # 5 s real time
		t += DT
		var l := loser + dir * minf(t, 0.5)
		cam.update_camera(DT * Engine.time_scale, winner, l)
		if not failed and not _check_frame(cam, prev_pos, prev_look, "%s f%d" % [tag, i]):
			failed = true
		prev_pos = cam.base_position()
		prev_look = cam.base_look()
		if i == 78:
			var size := cam.base_position().distance_to(cam.base_look()) * tan(deg_to_rad(cam.fov) * 0.5)
			assert_lt(size, d0 * 0.95, "%s: push-in visible at 1.3 s (framed height %.2f -> %.2f)" % [tag, d0, size])
		if i == 180 or i == 299:
			# Worst case: the loser's body lies towards the camera; the winner raises his arms.
			var tc := cam.base_position() - l
			tc.y = 0.0
			tc = tc.normalized()
			pts = [winner + Vector3(0, 2.2, 0), winner + Vector3(0, 0.02, 0),
				l - dir * 0.1 + Vector3(0, 0.25, 0), l + dir * 1.7 + Vector3(0, 0.2, 0), l + tc * 1.5 + Vector3(0, 0.15, 0)]
			for q in pts:
				assert_true(_on_screen(_screen(cam, q), 0.03), "%s t=%.1f: in frame %s -> %s" % [tag, t, q, _screen(cam, q)])
	_done()


func test_ko_finish_fits_both_bodies() -> void:
	_check_ko(Vector3.ZERO, PI / 2.0)
	_check_ko(Vector3(3.1, 0, 0), PI / 2.0)
	_check_ko(Vector3(-1.5, 0, 2.5), 0.7)


func test_finish_uses_wall_clock() -> void:
	var cam := _make()
	cam.use_wall_clock = true
	cam.update_camera(DT, Vector3(-0.6, 0, 0), Vector3(0.6, 0, 0))
	cam.play_finish(&"ko", Vector3(-0.6, 0, 0), Vector3(0.6, 0, 0))
	cam.update_camera(DT * 0.3, Vector3(-0.6, 0, 0), Vector3(0.6, 0, 0))
	var t0 := Time.get_ticks_usec()
	for i in 4:
		OS.delay_msec(120)  # hitches
		cam.update_camera(DT * 0.3, Vector3(-0.6, 0, 0), Vector3(0.6, 0, 0))
	var real := float(Time.get_ticks_usec() - t0) / 1e6
	assert_near(cam.finish_time(), real, 0.03, "finish time follows the wall clock")
	_done()
