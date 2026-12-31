class_name HudPreview extends Node3D
## Visual test bed for the HUD: a stand-in arena backdrop, fake fighter data with animated
## health / stamina drops and periodic fake hit events.
##
## Run with `-- --screenshot` (optionally `--shot=name`) to save a PNG after ~1.5 s to
## `user://<name>.png` and `res://build/screens/<name>.png`, then quit.
##
## Phase 5: `--grapple=<state>` (clinch, guard, mount, back, ...), `--corner=red|blue` (top)
## and `--choke=0..1` pin the grapple label / choke meter; without `--grapple` the preview
## cycles through every grapple state, with a rising choke in back control. The event feed
## then mixes ground strikes and grapple events. `--banner=ko|tko|submission` shows the
## fight result panel. `--duel=<left|right|up|down>` shows the position duel (the corner moves
## that way), `--deny=<dir>` the other corner's block, `--counter` a counter window, `--hint=<id>`
## a grapple hint. `--pad` (or `--pad=p1` / `--pad=p2`) shows the controller help layout.

class FakeHealth extends RefCounted:
	var head := 100.0
	var body := 100.0
	var leg_l := 100.0
	var leg_r := 100.0


class FakeFighter extends RefCounted:
	var health := FakeHealth.new()
	var stamina := 100.0
	var max_stamina := 100.0
	var guard := 0.0

	func block_weight() -> float:
		return guard


class FakeEvent extends RefCounted:
	var type: StringName = &"hit"
	var attacker := 0
	var strike: StringName = &"jab"
	var damage := 0.0
	var counter := false


const STRIKES: Array[StringName] = [&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut",
	&"leg_kick", &"body_kick", &"head_kick"]
const GROUND_STRIKES: Array[StringName] = [&"g_punch", &"g_elbow", &"g_body", &"knee",
	&"g_up_punch", &"short_punch", &"c_elbow"]
## [type, strike] grapple feed events, cycled.
const GRAPPLE_EVENTS := [[&"takedown", &"half_guard"], [&"position", &"mount"],
	[&"sprawl", &""], [&"choke", &""], [&"sweep", &"half_guard"], [&"clinch", &""],
	[&"choke_escape", &""], [&"standup", &""], [&"denied", &"advance"], [&"held", &"getup"]]
const CYCLE: Array[StringName] = [&"", &"clinch", &"takedown", &"guard", &"half_guard",
	&"side_control", &"mount", &"back", &"standup"]
const CYCLE_S := 1.6

var hud: Hud
var red := FakeFighter.new()
var blue := FakeFighter.new()
var _t := 0.0
var _next_event := 0.35
var _event_i := 0
var _screenshot := false
var _shot_name := "hud_preview"
var _shot_done := false
var _g_state: StringName = &""
var _g_corner: StringName = &"red"
var _g_choke := 0.0
var _g_pinned := false
var _banner_method: StringName = &""
var _pad_p1 := false
var _pad_p2 := false
var _duel_dir: StringName = &""
var _duel_deny: StringName = &""
var _duel_counter := false
var _hint: StringName = &""
var _states: Array[FighterCombatState] = []
var banner: FightBanner


func _ready() -> void:
	InputSetup.register_actions()
	for a: String in OS.get_cmdline_user_args():
		if a == "--screenshot":
			_screenshot = true
		elif a.begins_with("--size="):
			var wh := a.substr(7).split("x")
			get_window().mode = Window.MODE_WINDOWED
			get_window().size = Vector2i(int(wh[0]), int(wh[1]))
		elif a.begins_with("--shot="):
			_shot_name = a.substr(7)
		elif a.begins_with("--grapple="):
			_g_state = StringName(a.substr(10))
			_g_pinned = true
		elif a.begins_with("--corner="):
			_g_corner = StringName(a.substr(9))
		elif a.begins_with("--choke="):
			_g_choke = float(a.substr(8))
		elif a == "--pad":
			_pad_p1 = true
			_pad_p2 = true
		elif a.begins_with("--pad="):
			_pad_p1 = a.substr(6) == "p1"
			_pad_p2 = a.substr(6) == "p2"
		elif a.begins_with("--duel="):
			_duel_dir = StringName(a.substr(7))
		elif a.begins_with("--deny="):
			_duel_deny = StringName(a.substr(7))
		elif a == "--counter":
			_duel_counter = true
		elif a.begins_with("--hint="):
			_hint = StringName(a.substr(7))
		elif a.begins_with("--banner="):
			_banner_method = StringName(a.substr(9))
	for i in 2:
		_states.append(FighterCombatState.new(FighterAttributes.ARCHETYPES[&"striker"].attributes))
	_build_backdrop()
	hud = Hud.new()
	add_child(hud)
	hud.set_fighters({&"name": "Marco Ruiz", &"archetype": "striker"},
		{&"name": "Ivan Petrov", &"archetype": "wrestler"})
	hud.set_quality(2)
	hud.set_pad_connected(_pad_p1, _pad_p2)
	hud.quality_selected.connect(func(q: int) -> void: print("quality_selected ", q))
	hud.auto_block_toggled.connect(func(on: bool) -> void: print("auto_block ", on))
	hud.p2_control_toggled.connect(func(on: bool) -> void: print("p2_control ", on))
	hud.perf_toggled.connect(func() -> void: print("perf_toggled"))
	hud.reset_requested.connect(_reset)
	banner = FightBanner.new()
	hud.add_child(banner)
	# Start from a mid-fight state so every colour tier shows up in the screenshot.
	red.health.head = 82.0
	red.health.body = 64.0
	red.health.leg_l = 47.0
	red.health.leg_r = 91.0
	red.stamina = 71.0
	blue.health.head = 38.0
	blue.health.body = 71.0
	blue.health.leg_l = 18.0
	blue.health.leg_r = 66.0
	blue.stamina = 30.0


func _reset() -> void:
	red = FakeFighter.new()
	blue = FakeFighter.new()
	print("reset_requested")


func _process(delta: float) -> void:
	_t += delta
	# Guard flickers on the blue corner, stamina drifts down into the pulsing range.
	blue.guard = 1.0 if fmod(_t, 2.4) > 0.5 else 0.0
	blue.stamina = maxf(8.0, blue.stamina - delta * 6.0)
	red.stamina = minf(red.max_stamina, red.stamina + delta * 3.0)
	if _t >= _next_event:
		_fire_event()
		_next_event = _t + (0.22 if _t < 1.5 else 1.1)
	hud.update_combat(red, blue, _t * 1000.0)
	if not _g_pinned:
		var k := int(_t / CYCLE_S) % CYCLE.size()
		_g_state = CYCLE[k]
		_g_corner = &"red" if (int(_t / (CYCLE_S * CYCLE.size())) % 2) == 0 else &"blue"
		_g_choke = clampf((fmod(_t, CYCLE_S) - 0.3) / (CYCLE_S - 0.4), 0.0, 1.0) if _g_state == &"back" else 0.0
	hud.update_grapple(_g_state, _g_corner if _g_state != &"" else &"", _g_choke)
	_update_duel(delta)
	hud.set_hint(_hint, _pad_p1)
	if _banner_method != &"" and _t >= 0.6 and not banner.is_result_visible():
		var finish := "Rear-naked choke" if _banner_method == &"submission" else "Head kick"
		var blue_wins := _g_corner == &"blue"
		banner.show_result(_banner_method, "Ivan Petrov" if blue_wins else "Marco Ruiz",
			FightBanner.BLUE if blue_wins else FightBanner.RED, finish, 192.0)

	if _screenshot and not _shot_done and _t >= 1.5:
		_shot_done = true
		_take_screenshot()


func _update_duel(delta: float) -> void:
	var mover := _states[0 if _g_corner == &"red" else 1]
	var other := _states[1 if _g_corner == &"red" else 0]
	mover.g_dir = _duel_dir
	mover.g_action = &"getup" if _duel_dir == &"up" else (&"sweep" if _duel_dir == &"down" else &"advance")
	mover.g_action_len = 1.2
	mover.g_action_time = fmod(_t, 1.2)
	mover.g_open = mover.g_action_time < 1.2 * GrappleData.DENY_UNTIL
	other.g_deny = _duel_deny
	mover.g_counter = GrappleData.COUNTER_WINDOW * 0.7 if _duel_counter else 0.0
	hud.update_ground_duel(_g_state != &"", hud.get_viewport().get_visible_rect().size * Vector2(0.5, 0.52),
			_states[0], _states[1], 3, delta)


func _fire_event() -> void:
	var e := FakeEvent.new()
	var i := _event_i
	_event_i += 1
	var red_attacks := i % 2 == 0
	e.attacker = 0 if red_attacks else 1
	if _g_state != &"" and i % 3 == 2:
		var ge: Array = GRAPPLE_EVENTS[int(i / 3.0) % GRAPPLE_EVENTS.size()]
		e.type = ge[0]
		e.strike = ge[1]
		hud.show_combat_event(e, &"red" if red_attacks else &"blue")
		return
	if _g_state != &"":
		e.strike = GROUND_STRIKES[i % GROUND_STRIKES.size()]
	else:
		e.strike = STRIKES[(i * 3) % STRIKES.size()]
	var defender := blue if red_attacks else red
	e.type = &"blocked" if i % 3 == 1 else &"hit"
	e.counter = i % 4 == 2 and e.type == &"hit"
	e.damage = 1.4 if e.type == &"blocked" else 3.0 + float(i % 5) * 1.7
	if e.type == &"hit":
		match e.strike:
			&"leg_kick":
				defender.health.leg_l = maxf(0.0, defender.health.leg_l - e.damage)
			&"body_kick", &"lead_hook":
				defender.health.body = maxf(0.0, defender.health.body - e.damage)
			_:
				defender.health.head = maxf(0.0, defender.health.head - e.damage)
	hud.show_combat_event(e, &"red" if red_attacks else &"blue")


func _take_screenshot() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var user_path := "user://%s.png" % _shot_name
	img.save_png(user_path)
	var dir := ProjectSettings.globalize_path("res://build/screens")
	DirAccess.make_dir_recursive_absolute(dir)
	var out := dir.path_join(_shot_name + ".png")
	DirAccess.copy_absolute(ProjectSettings.globalize_path(user_path), out)
	print("screenshot: ", out, " (", img.get_width(), "x", img.get_height(), ")")
	print("perf stats: ", hud.perf_overlay.stats)
	get_tree().quit()


func _build_backdrop() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.03, 0.03, 0.045)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.25, 0.25, 0.3)
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	env.environment = e
	add_child(env)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 3.2, 8.5)
	cam.fov = 50
	add_child(cam)
	cam.look_at(Vector3(0, 0.9, 0))

	var mat := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 4.8
	cyl.bottom_radius = 4.8
	cyl.height = 0.2
	cyl.radial_segments = 8
	mat.mesh = cyl
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.82, 0.82, 0.8)
	m.roughness = 0.9
	mat.material_override = m
	mat.position.y = -0.1
	add_child(mat)

	for i in 8:
		var post := MeshInstance3D.new()
		var pm := CylinderMesh.new()
		pm.top_radius = 0.08
		pm.bottom_radius = 0.08
		pm.height = 1.8
		post.mesh = pm
		var pmat := StandardMaterial3D.new()
		pmat.albedo_color = Color(0.1, 0.1, 0.12)
		post.material_override = pmat
		var a := TAU * (float(i) + 0.5) / 8.0
		post.position = Vector3(sin(a) * 4.9, 0.9, cos(a) * 4.9)
		add_child(post)

	for side in 2:
		var body := MeshInstance3D.new()
		var cap := CapsuleMesh.new()
		cap.radius = 0.32
		cap.height = 1.8
		body.mesh = cap
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.85, 0.2, 0.2) if side == 0 else Color(0.2, 0.35, 0.9)
		body.material_override = bm
		body.position = Vector3(-0.9 if side == 0 else 0.9, 0.9, 0)
		add_child(body)

	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 7, 0)
	spot.rotation_degrees = Vector3(-90, 0, 0)
	spot.spot_range = 12
	spot.spot_angle = 45
	spot.light_energy = 6
	spot.shadow_enabled = true
	add_child(spot)
