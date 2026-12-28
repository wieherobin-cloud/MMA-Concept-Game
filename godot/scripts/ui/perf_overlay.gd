class_name PerfOverlay extends PanelContainer
## In-game performance panel.
##
## Samples every frame into fixed ring buffers (no allocation per frame) and refreshes its
## text 4x per second. `stats` is updated even while the panel is hidden, so a benchmark
## can read it at any time.

const WINDOW_S := 10.0
const CAPACITY := 4096 # frames in the 10 s window (enough for ~400 FPS)
const REFRESH_S := 0.25

## avg_fps (10 s), low1_fps (1% low), p99_ms, fps, frame_ms, cpu_ms, render_cpu_ms, gpu_ms, draw_calls,
## primitives, vram_mb, static_mb, frames (in window)
var stats: Dictionary = {
	&"fps": 0.0, &"avg_fps": 0.0, &"low1_fps": 0.0, &"frame_ms": 0.0, &"p99_ms": 0.0,
	&"cpu_ms": 0.0, &"draw_calls": 0, &"primitives": 0, &"vram_mb": 0.0, &"static_mb": 0.0,
	&"frames": 0, &"render_cpu_ms": 0.0, &"gpu_ms": 0.0,
}

var _ring := PackedFloat32Array()
var _sorted := PackedFloat32Array()
var _head := 0
var _count := 0
var _window_sum := 0.0
var _last_us := -1
var _refresh_acc := 0.0
var _cpu_acc := 0.0
var _cpu_n := 0
var _rcpu_acc := 0.0
var _gpu_acc := 0.0
var _vp_rid := RID()
## Frames to ignore after start / reset (loading hitches would poison the 1% low).
var _warmup := 5

var _values: Array[Label] = []
var _font: Font
var _mono: Font

const ROWS := [
	[&"fps", "FPS"], [&"avg_fps", "Avg FPS (10 s)"], [&"low1_fps", "1% low FPS"],
	[&"frame_ms", "Frame ms"], [&"p99_ms", "p99 frame ms"], [&"cpu_ms", "CPU max ms (proc+phys)"],
	[&"render_cpu_ms", "Render CPU ms"], [&"gpu_ms", "GPU ms"], [&"draw_calls", "Draw calls"],
	[&"primitives", "Primitives"], [&"vram_mb", "Video mem MB"],
	[&"static_mb", "Static mem MB"],
]

const C_OK := Color(0.37, 0.88, 0.48)
const C_WARN := Color(0.94, 0.75, 0.25)
const C_BAD := Color(1.0, 0.33, 0.33)
const C_PLAIN := Color(0.92, 0.93, 0.96)


func _init() -> void:
	_ring.resize(CAPACITY)
	_sorted.resize(CAPACITY)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vp_rid = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_vp_rid, true)
	_mono = _make_mono()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.02, 0.025, 0.035, 0.8)
	sb.border_color = Color(1, 1, 1, 0.1)
	sb.set_border_width_all(1)
	sb.border_width_top = 2
	sb.border_color = Color(0.35, 0.38, 0.45, 0.6)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	add_theme_stylebox_override(&"panel", sb)

	var v := VBoxContainer.new()
	v.add_theme_constant_override(&"separation", 0)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)

	var title := Label.new()
	title.text = "PERFORMANCE"
	title.add_theme_font_size_override(&"font_size", 13)
	title.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.5))
	v.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 0)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(grid)
	for row: Array in ROWS:
		var l := Label.new()
		l.text = row[1]
		l.add_theme_font_override(&"font", _mono)
		l.add_theme_font_size_override(&"font_size", 15)
		l.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.6))
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(l)
		var val := Label.new()
		val.text = "-"
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		val.custom_minimum_size.x = 72
		val.add_theme_font_override(&"font", _mono)
		val.add_theme_font_size_override(&"font_size", 15)
		val.add_theme_color_override(&"font_color", C_PLAIN)
		grid.add_child(val)
		_values.append(val)

	var hint := Label.new()
	hint.text = "F3 / ` to toggle"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override(&"font_size", 12)
	hint.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.35))
	v.add_child(hint)


static func _make_mono() -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "Courier New", "monospace"])
	return f


func toggle() -> void:
	visible = not visible


## Clears the rolling window (e.g. after a quality change, before a benchmark sample).
func reset_window() -> void:
	_head = 0
	_count = 0
	_window_sum = 0.0
	_last_us = -1
	_cpu_acc = 0.0
	_cpu_n = 0
	_rcpu_acc = 0.0
	_gpu_acc = 0.0
	_warmup = 2


func _process(delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _warmup > 0:
		_warmup -= 1
		_last_us = now
		return
	if _last_us >= 0:
		var dt := float(now - _last_us) / 1_000_000.0
		_push(dt)
	_last_us = now
	# Godot reports the worst process / physics time of the last second here.
	_cpu_acc += (Performance.get_monitor(Performance.TIME_PROCESS) \
		+ Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0
	_cpu_n += 1
	_rcpu_acc += RenderingServer.viewport_get_measured_render_time_cpu(_vp_rid) \
		+ RenderingServer.get_frame_setup_time_cpu()
	_gpu_acc += RenderingServer.viewport_get_measured_render_time_gpu(_vp_rid)

	_refresh_acc += delta
	if _refresh_acc >= REFRESH_S:
		_refresh_acc = 0.0
		_compute()
		if visible:
			_write_text()


func _push(dt: float) -> void:
	var idx := (_head + _count) % CAPACITY
	if _count == CAPACITY:
		_window_sum -= _ring[_head]
		_head = (_head + 1) % CAPACITY
		idx = (_head + _count - 1) % CAPACITY
	else:
		_count += 1
	_ring[idx] = dt
	_window_sum += dt
	while _count > 1 and _window_sum > WINDOW_S:
		_window_sum -= _ring[_head]
		_head = (_head + 1) % CAPACITY
		_count -= 1


func _compute() -> void:
	if _count == 0:
		return
	var last: float = _ring[(_head + _count - 1) % CAPACITY]
	stats[&"frame_ms"] = last * 1000.0
	# Current FPS: average over the last ~0.25 s (single-frame FPS is too jittery to read).
	var acc := 0.0
	var n := 0
	var i := _count - 1
	while i >= 0 and acc < REFRESH_S:
		acc += _ring[(_head + i) % CAPACITY]
		n += 1
		i -= 1
	stats[&"fps"] = float(n) / acc if acc > 0.0 else 0.0
	stats[&"avg_fps"] = float(_count) / _window_sum if _window_sum > 0.0 else 0.0
	stats[&"frames"] = _count

	# Sort a copy of the window (scratch buffer, no allocation) for percentiles.
	for k in _count:
		_sorted[k] = _ring[(_head + k) % CAPACITY]
	for k in range(_count, CAPACITY):
		_sorted[k] = 0.0
	_sorted.sort() # ascending; the window occupies the top _count entries
	var base := CAPACITY - _count
	var p99_idx := base + mini(_count - 1, int(floor(float(_count) * 0.99)))
	stats[&"p99_ms"] = _sorted[p99_idx] * 1000.0
	var worst := maxi(1, int(ceil(float(_count) * 0.01)))
	var worst_sum := 0.0
	for k in worst:
		worst_sum += _sorted[CAPACITY - 1 - k]
	stats[&"low1_fps"] = float(worst) / worst_sum if worst_sum > 0.0 else 0.0

	stats[&"cpu_ms"] = _cpu_acc / float(maxi(1, _cpu_n))
	stats[&"render_cpu_ms"] = _rcpu_acc / float(maxi(1, _cpu_n))
	stats[&"gpu_ms"] = _gpu_acc / float(maxi(1, _cpu_n))
	_rcpu_acc = 0.0
	_gpu_acc = 0.0
	_cpu_acc = 0.0
	_cpu_n = 0
	stats[&"draw_calls"] = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	stats[&"primitives"] = RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	stats[&"vram_mb"] = float(RenderingServer.get_rendering_info(
		RenderingServer.RENDERING_INFO_VIDEO_MEM_USED)) / 1048576.0
	stats[&"static_mb"] = Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0


func _fps_color(fps: float) -> Color:
	return C_OK if fps >= 58.0 else (C_WARN if fps >= 45.0 else C_BAD)


func _ms_color(ms: float) -> Color:
	return C_OK if ms <= 17.5 else (C_WARN if ms <= 25.0 else C_BAD)


func _write_text() -> void:
	_set_row(0, "%.0f" % stats[&"fps"], _fps_color(stats[&"fps"]))
	_set_row(1, "%.1f" % stats[&"avg_fps"], _fps_color(stats[&"avg_fps"]))
	_set_row(2, "%.1f" % stats[&"low1_fps"], _fps_color(stats[&"low1_fps"]))
	_set_row(3, "%.2f" % stats[&"frame_ms"], _ms_color(stats[&"frame_ms"]))
	_set_row(4, "%.2f" % stats[&"p99_ms"], _ms_color(stats[&"p99_ms"]))
	_set_row(5, "%.2f" % stats[&"cpu_ms"], C_PLAIN)
	_set_row(6, "%.2f" % stats[&"render_cpu_ms"], C_PLAIN)
	_set_row(7, "%.2f" % stats[&"gpu_ms"], _ms_color(stats[&"gpu_ms"]))
	_set_row(8, str(stats[&"draw_calls"]), C_PLAIN)
	_set_row(9, _thousands(int(stats[&"primitives"])), C_PLAIN)
	_set_row(10, "%.0f" % stats[&"vram_mb"], C_PLAIN)
	_set_row(11, "%.1f" % stats[&"static_mb"], C_PLAIN)


func _set_row(i: int, text: String, color: Color) -> void:
	var l := _values[i]
	if l.text != text:
		l.text = text
	l.add_theme_color_override(&"font_color", color)


static func _thousands(n: int) -> String:
	var s := str(n)
	var out := ""
	var c := 0
	for k in range(s.length() - 1, -1, -1):
		out = s[k] + out
		c += 1
		if c % 3 == 0 and k > 0:
			out = "," + out
	return out
