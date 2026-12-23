class_name AnimLoops
extends Node3D
## Animation comparison loops: scripted fights that run through the REAL simulation
## (CombatSystem + GrappleSystem, 60 Hz, same step order as Game) in the arena, filmed from a
## close broadcast-style camera. Started by character_preview with `-- --loops`:
##
##   Godot_v4.8-stable_win64.exe --path . --resolution 1280x720 --fixed-fps 60 \
##       --write-movie build/loops/before_combo.avi res://scenes/character_preview.tscn \
##       -- --loops --seq=combo --tag=before
##
## Sequences (SEQS): footwork, combo, kicks, hits, knockdown, ko (ends in a KO), grapple, legs (leg
## kicks fresh, hurt and with dead legs ending in a leg knockdown), bodydown (body knockdown with
## get-up, then a body-shot TKO falling forward), facedown (body-shot TKO: forward KO face down),
## sidecurl (body knockdown, curled on the side, get-up), comeround (KO, comes round, sits up;
## --noclips), flashfront (forward flash knockdown, preset), groundtko (ground stoppage, preset),
## comeface (face-down KO, comes round, onto the seat; --noclips).
## `-- --cam=side`: low camera from the
## other side (fall reviews). Each writes
## build/loops/<tag>_<seq>_fNN.png (up to FRAMES key frames: strike contacts, hits, grapple
## changes and a regular interval; the same moments before and after) and a contact sheet
## <tag>_<seq>_sheet.png, then quits (Movie Maker finishes the .avi on quit).
## `-- --clips` turns the whole hybrid UAL1 clip layer on, `-- --noclips` all of it off. `-- --ual2` /
## `-- --noual2`: UAL2 get-up and heavy-hit stagger on / off. `--a=<tag> --b=<tag>` picks the compared tags.
## `-- --loops-compare --seq=<name>` (any renderer) builds compare_<seq>.png from the
## before / after frames: before on the left, after on the right.
##
## The scripts only write commands and intents (like a player) plus a few direct state
## presets for the hurt sequences (daze, body health), so the simulation decides every
## hit. Animation changes cannot change what happens: before and after frames show the
## same moments.

const SEQS: Array[StringName] = [&"footwork", &"combo", &"kicks", &"hits", &"knockdown", &"ko", &"grapple",
		&"legs", &"bodydown", &"react_head", &"react_body", &"react_misc",
		&"facedown", &"sidecurl", &"comeround", &"flashfront", &"groundtko", &"comeface"]
const LENGTH := { &"footwork": 9.0, &"combo": 8.0, &"kicks": 8.0, &"hits": 9.0, &"knockdown": 9.0, &"ko": 6.5,
		&"grapple": 26.0, &"legs": 10.8, &"bodydown": 8.0, &"react_head": 7.6, &"react_body": 7.6, &"react_misc": 7.6,
		&"facedown": 5.5, &"sidecurl": 7.5, &"comeround": 16.0, &"flashfront": 7.0, &"groundtko": 8.0, &"comeface": 16.0 }
const FRAMES := 24
## Sequences that need more key frames than FRAMES (legs: kicks, fall, lying and get-up).
const FRAMES_SEQ := { &"legs": 36, &"comeround": 32, &"comeface": 32 }
const OUT_DIR := "res://build/loops"

var seq: StringName = &"combo"
var tag := "before"
var red: Fighter
var blue: Fighter
var combat := CombatSystem.new()
var bounds := OctagonBounds.new(Arena.CAGE_INRADIUS)
var camera: Camera3D
var arena: Arena

var _step := 0
var _t := 0.0
var _len := 8.0
var _frames: Array[Image] = []
var _pending := 0
var _shots := PackedFloat64Array()
var _prev_phase: Array[StringName] = [&"", &""]
var _prev_g: StringName = &""
var _next_tick := 0.25
var _done := false
var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _cam_init := false
var _flags := {}
var _side_cam := OS.get_cmdline_user_args().has("--cam=side")
# Compare: left / right tags (`--a=`, `--b=`).
var _tag_a := "before"
var _tag_b := "after"


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seq="):
			seq = StringName(arg.substr(6))
		elif arg.begins_with("--tag="):
			tag = arg.substr(6)
		elif arg.begins_with("--a="):
			_tag_a = arg.substr(4)
		elif arg.begins_with("--b="):
			_tag_b = arg.substr(4)
	if OS.get_cmdline_user_args().has("--loops-compare"):
		_compare.call_deferred()
		return
	_len = float(LENGTH.get(seq, 8.0))
	var env := ArenaEnvironment.new()
	add_child(env)
	arena = Arena.new()
	add_child(arena)
	var preset := GameSettings.preset()
	arena.apply_quality(preset)
	env.apply_quality(preset)
	camera = Camera3D.new()
	camera.fov = 32.0
	camera.near = 0.05
	add_child(camera)
	camera.current = true
	var ids := _fighters()
	red = Fighter.new()
	red.setup(FighterAttributes.ARCHETYPES[ids[0]], &"red")
	blue = Fighter.new()
	blue.setup(FighterAttributes.ARCHETYPES[ids[1]], &"blue")
	add_child(red)
	add_child(blue)
	if OS.get_cmdline_user_args().has("--clips"):
		# Hybrid UAL1 clip layer on (FighterAnimator.clip_layer_enabled).
		red.visual.animator.clip_layer_enabled = true
		blue.visual.animator.clip_layer_enabled = true
	for fv: Fighter in [red, blue]:
		var an := fv.visual.animator
		if OS.get_cmdline_user_args().has("--ual2"):
			an.clip_getup_enabled = true
			an.clip_stagger_enabled = true
		if OS.get_cmdline_user_args().has("--noual2"):
			an.clip_getup_enabled = false
			an.clip_stagger_enabled = false
	if OS.get_cmdline_user_args().has("--noclips"):
		# Fully procedural (no Death01 KO fall either).
		red.visual.animator.clip_ko_enabled = false
		blue.visual.animator.clip_ko_enabled = false
	if OS.get_cmdline_user_args().has("--hitreact"):
		# HitReactions through the proposed FighterAnimator hook (hit_reaction_preview.gd).
		var pv := load("res://scripts/animation/hit_reaction_preview.gd")
		for fv: Fighter in [red, blue]:
			pv.use(fv.visual, true)
	red.reset_combat()
	blue.reset_combat()
	combat.reset(red, blue, 7)
	combat.grapple.cage_inradius = Arena.CAGE_INRADIUS
	var d := _start_dist()
	red.movement.reset(-d / 2.0, 0.0, PI / 2.0)
	blue.movement.reset(d / 2.0, 0.0, -PI / 2.0)
	if seq == &"grapple":
		combat.grapple.force_roll = 0.0
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))


func _fighters() -> Array[StringName]:
	match seq:
		&"grapple":
			return [&"wrestler", &"bjj"]
		&"footwork":
			return [&"striker", &"bjj"]
		&"knockdown":
			return [&"striker", &"wrestler"]
	return [&"striker", &"wrestler"]


func _start_dist() -> float:
	match seq:
		&"footwork":
			return 2.0
		&"combo":
			return 1.05
		&"kicks":
			return 1.15
		&"hits":
			return 1.05
		&"knockdown", &"ko", &"comeround", &"flashfront":
			return 1.05
		&"legs", &"bodydown", &"facedown", &"sidecurl", &"groundtko", &"comeface":
			return 1.15
		&"react_head", &"react_body", &"react_misc":
			return 1.05
		&"grapple":
			return 1.25
	return 1.2


func _physics_process(dt: float) -> void:
	if _done or red == null:
		return
	_t = _step * dt
	_script(red, blue)
	combat.pre_step(dt, red, blue)
	red.fixed_update(dt, blue)
	blue.fixed_update(dt, red)
	for i in 2:
		FighterMovement.separate_fighters(red.movement, blue.movement)
		bounds.constrain(red.movement)
		bounds.constrain(blue.movement)
	combat.post_step(dt, red, blue)
	_step += 1
	_schedule_shots()


## Key frames: each strike at the start of its active phase, 0.1 s after every hit or
## state event, 0.4 s after a grapple state change, and a regular interval in between.
func _schedule_shots() -> void:
	var t := _step / 60.0
	if String(seq).begins_with("react_"):
		# Hit reactions: four frames per landed / blocked hit (impact, snap, follow-through,
		# settle), nothing else.
		for e: CombatEvent in combat.events:
			if e.type == &"hit" or e.type == &"blocked":
				for o: float in [0.05, 0.15, 0.3, 0.55]:
					_add_shot(t + o)
		return
	var fs: Array[Fighter] = [red, blue]
	for i in 2:
		var c := fs[i].combat
		var ph: StringName = c.phase if c.strike != &"" else &""
		if ph == &"active" and _prev_phase[i] != &"active":
			_add_shot(t)
		_prev_phase[i] = ph
	for e: CombatEvent in combat.events:
		_add_shot(t + 0.1)
	if combat.grapple.state != _prev_g:
		_prev_g = combat.grapple.state
		_add_shot(t + 0.4)
	var tick := 0.5 if seq == &"footwork" else (1.2 if seq == &"grapple" else 0.9)
	if seq == &"ko" and t > 2.25 and t < 3.4:
		tick = 0.1  # the KO fall: every 0.1 s
	for fv: Fighter in [red, blue]:
		if fv.combat.down_state == &"getting_up" or fv.combat.down_state == &"falling":
			tick = 0.12  # falls and get-ups: dense frames
			_next_tick = minf(_next_tick, t + tick)
	if (seq == &"legs" and t > 4.4) or (seq == &"bodydown" and t > 0.8) \
			or ((seq == &"facedown" or seq == &"sidecurl") and t > 0.8 and tick > 0.2) \
			or (seq == &"groundtko" and t > 0.5):
		tick = 0.3  # falls and get-ups
	if (seq == &"comeround" or seq == &"comeface") and t > 3.4:
		tick = 0.5  # lying, coming round, sitting up
	if t >= _next_tick:
		_next_tick += tick
		_add_shot(t)


func _add_shot(at: float) -> void:
	for s in _shots:
		if absf(s - at) < 0.06:
			return
	_shots.append(at)
	_shots.sort()


func _process(delta: float) -> void:
	if red == null or _done:
		return
	var alpha := Engine.get_physics_interpolation_fraction()
	red.render_update(alpha, delta)
	blue.render_update(alpha, delta)
	_update_camera(delta)
	arena.update_visual(_t)
	# Key frames (see _schedule_shots).
	if _shots.size() > 0 and _t >= _shots[0] and _frames.size() + _pending < int(FRAMES_SEQ.get(seq, FRAMES)):
		while _shots.size() > 0 and _t >= _shots[0]:
			_shots.remove_at(0)
		_pending += 1
		_grab.call_deferred()
	if _t >= _len:
		_done = true
		_finish.call_deferred()


func _grab() -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	img.resize(640, 360, Image.INTERPOLATE_BILINEAR)
	var i := _frames.size()
	_frames.append(img)
	_pending -= 1
	img.save_png(ProjectSettings.globalize_path(OUT_DIR).path_join("%s_%s_f%02d.png" % [tag, seq, i]))


func _finish() -> void:
	while _pending > 0:
		await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var cols := 4
	var rows := ceili(_frames.size() / float(cols))
	var sheet := Image.create(cols * 480, maxi(rows, 1) * 270, false, Image.FORMAT_RGB8)
	for i in _frames.size():
		var f := _frames[i].duplicate() as Image
		f.resize(480, 270, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(f, Rect2i(0, 0, 480, 270), Vector2i((i % cols) * 480, (i / cols) * 270))
	sheet.save_png(ProjectSettings.globalize_path(OUT_DIR).path_join("%s_%s_sheet.png" % [tag, seq]))
	print("loops: %s %s done, %d frames" % [tag, seq, _frames.size()])
	get_tree().quit()


## Close broadcast camera: perpendicular to the fighter line, damped, lower on the ground.
func _update_camera(delta: float) -> void:
	var a := red.position
	var b := blue.position
	var mid := (a + b) * 0.5
	var line := b - a
	line.y = 0.0
	if line.length() < 0.1:
		line = Vector3(1, 0, 0)
	line = line.normalized()
	var side := Vector3(-line.z, 0.0, line.x)
	if side.z < 0.0:
		side = -side
	var ground := combat.grapple.state != &"" and combat.grapple.state != &"clinch"
	var dist := 3.7 + maxf(0.0, (a - b).length() - 1.2) * 0.8
	var look := mid + Vector3(0, 0.55 if ground else 1.05, 0)
	var pos := mid + side * dist + Vector3(0, 1.9 if ground else 1.55, 0) - line * 0.6
	if _side_cam:
		# `-- --cam=side` (fall reviews): low, from the opposite side of the broadcast camera, so
		# heights, contacts with the mat and the fold of the trunk read in profile.
		look = mid + Vector3(0, 0.45, 0)
		pos = mid - side * dist + Vector3(0, 0.6, 0) + line * 0.4
	if not _cam_init:
		_cam_init = true
		_cam_pos = pos
		_cam_look = look
	var k := 1.0 - exp(-2.5 * delta)
	_cam_pos = _cam_pos.lerp(pos, k)
	_cam_look = _cam_look.lerp(look, 1.0 - exp(-5.0 * delta))
	camera.look_at_from_position(_cam_pos, _cam_look)


# -----------------------------------------------------------------------------
# Scripts
# -----------------------------------------------------------------------------

## True once when the sequence time passes `at` (edge-triggered command).
func _at(at: float) -> bool:
	return _t >= at and _t < at + 0.5 / 60.0 + 1e-6


func _move(f: Fighter, fwd: float, right: float, fast := false) -> void:
	var y := f.movement.yaw
	var x := sin(y) * fwd - cos(y) * right
	var z := cos(y) * fwd + sin(y) * right
	f.intent.set_to(x, z, fast)


func _dist() -> float:
	return Vector2(red.movement.x - blue.movement.x, red.movement.z - blue.movement.z).length()


func _strike(f: Fighter, id: StringName, body := false) -> void:
	f.commands.strike = id
	f.commands.body_level = body


func _script(r: Fighter, b: Fighter) -> void:
	_move(r, 0.0, 0.0)
	_move(b, 0.0, 0.0)
	r.commands.body_level = false
	b.commands.body_level = false
	var t := _t
	match seq:
		&"footwork":
			# Red: step in, circle left, change direction, circle right, step out, burst in.
			if t > 0.8 and t < 1.6:
				_move(r, 0.8 if _dist() > 1.5 else 0.0, 0.0)
			elif t >= 1.6 and t < 3.4:
				_move(r, 0.0, -1.0)
			elif t >= 3.4 and t < 5.2:
				_move(r, 0.0, 1.0)
			elif t >= 5.2 and t < 6.0:
				_move(r, -1.0, 0.0)
			elif t >= 6.0 and t < 6.6:
				_move(r, 1.0 if _dist() > 1.4 else 0.0, 0.0, true)
			elif t >= 6.6 and t < 7.8:
				_move(r, -0.7, -0.7)
			# Blue: slow pressure, then pivots away.
			if t > 2.0 and t < 4.0:
				_move(b, 0.4 if _dist() > 1.6 else 0.0, 0.3)
			elif t >= 4.0 and t < 6.0:
				_move(b, 0.0, -0.6)
		&"combo":
			# Jab-cross-hook into guard; again into a high guard; then a body-head mix.
			if _at(0.7): _strike(r, &"jab")
			if _at(0.9): _strike(r, &"cross")
			if _at(1.2): _strike(r, &"lead_hook")
			b.commands.block = t > 2.6 and t < 4.6
			if _at(3.0): _strike(r, &"jab")
			if _at(3.2): _strike(r, &"cross")
			if _at(3.5): _strike(r, &"lead_hook")
			if _at(5.2): _strike(r, &"jab", true)
			if _at(5.45): _strike(r, &"cross")
			if _at(5.75): _strike(r, &"rear_hook")
			if _at(6.2): _strike(r, &"uppercut")
		&"kicks":
			if _at(0.7): _strike(r, &"leg_kick")
			if _at(2.5): _strike(r, &"body_kick")
			if _at(4.4): _strike(r, &"head_kick")
			b.commands.block = t > 4.2 and t < 5.6
			if _at(6.3): _strike(b, &"leg_kick")
		&"hits":
			# Blue takes a light combo, a heavy combo, a hurting body kick, then blocks.
			if _at(0.6): _strike(r, &"jab")
			if _at(0.85): _strike(r, &"jab")
			if _at(2.2): _strike(r, &"cross")
			if _at(2.45): _strike(r, &"rear_hook")
			if _at(4.0):
				b.health.body = 45.0
			if _at(4.2): _strike(r, &"body_kick")
			b.commands.block = t > 6.2
			if _at(6.6): _strike(r, &"jab")
			if _at(6.85): _strike(r, &"cross")
			if _at(7.2): _strike(r, &"lead_hook")
		&"knockdown":
			var s := b.combat
			var chin := DamageSystem.chin(s, b.health.head)
			if _at(0.4):
				s.daze = DamageSystem.ROCKED * chin * 1.25
				s.daze_delay = 30.0
			if _at(1.6): _strike(r, &"jab")
			if _at(2.2):
				s.daze = DamageSystem.KNOCKDOWN * chin - 4.0
			if _at(2.3): _strike(r, &"rear_hook")
			if t > 5.0 and s.down_state == &"" and _at(7.2):
				_strike(r, &"jab")
		&"ko":
			# Rocked, then a rear hook with the daze just under the KO threshold: knocked out.
			var s := b.combat
			var chin := DamageSystem.chin(s, b.health.head)
			if _at(0.4):
				s.daze = DamageSystem.ROCKED * chin * 1.25
				s.daze_delay = 30.0
			if _at(1.6): _strike(r, &"jab")
			if _at(2.2):
				s.daze = DamageSystem.KO * chin - 2.0
			if _at(2.3): _strike(r, &"rear_hook")
		&"grapple":
			_grapple_script(r, b)
		&"legs":
			# Leg kicks on a fresh, a hurt (limping) and a finished leg: the reaction grows with
			# the leg damage, the last kick takes the leg out (front knockdown, get-up).
			if _at(0.6): _strike(r, &"leg_kick")
			if _at(1.9):
				b.health.leg_l = 40.0
				b.health.leg_r = 40.0
			if _at(2.1): _strike(r, &"leg_kick")
			if _at(3.4): _strike(r, &"leg_kick")
			if _at(4.4):
				b.health.leg_l = 1.0
				b.health.leg_r = 1.0
			if _at(4.6): _strike(r, &"leg_kick")
		&"bodydown":
			# A body knockdown and get-up, then a TKO on the third knockdown (forward collapse).
			if _at(0.5):
				b.health.body = 2.0
			if _at(0.7): _strike(r, &"body_kick")
			if _at(5.0):
				b.combat.knockdowns = 2
				b.health.body = 0.0
			if _at(5.3): _strike(r, &"body_kick")
		&"facedown", &"comeface":
			# Body-shot TKO on the third knockdown: the forward KO, face down, no arm bracing.
			if _at(0.4):
				b.combat.knockdowns = 2
				b.health.body = 0.0
			if _at(0.7): _strike(r, &"body_kick")
		&"sidecurl":
			# Body knockdown: folds, posts, curls up on the side, lies, gets up.
			if _at(0.5):
				b.health.body = 2.0
			if _at(0.7): _strike(r, &"body_kick")
		&"comeround":
			# KO (as &"ko"), then the after-the-fight sequence: lying, comes round, sits up and
			# stays sitting. Run with --noclips (the Death01 clip path has no come-round yet).
			var s := b.combat
			var chin := DamageSystem.chin(s, b.health.head)
			if _at(0.4):
				s.daze = DamageSystem.ROCKED * chin * 1.25
				s.daze_delay = 30.0
			if _at(1.6): _strike(r, &"jab")
			if _at(2.2):
				s.daze = DamageSystem.KO * chin - 2.0
			if _at(2.3): _strike(r, &"rear_hook")
		&"flashfront":
			# Head knockdown forced to fall forward (preview preset: the sim only drops head
			# knockdowns backwards): knee and glove touch, quick get-up.
			var s := b.combat
			var chin := DamageSystem.chin(s, b.health.head)
			if _at(0.4):
				s.daze = DamageSystem.ROCKED * chin * 1.25
				s.daze_delay = 30.0
			if _at(1.0):
				s.daze = DamageSystem.KNOCKDOWN * chin - 4.0
			if _at(1.1): _strike(r, &"rear_hook")
			if s.down_state == &"falling":
				s.fall_kind = &"front"
		&"groundtko":
			# Referee stoppage under ground and pound (preview preset: the sim stops it in a
			# grapple position): straight into &"down", covering, then sits up.
			if _at(0.5):
				var s := b.combat
				s.ko = true
				s.fall_kind = &"back"
				s.fall_side = 0.3
				s.g_prev_state = &"mount"
				combat.grapple.prev_state = &"mount"
				s.down_state = &"down"
				s.down_timer = 0.0
				s.prev_down_timer = 0.0
				s.down_duration = INF
			if _t > 0.5:
				# (The grapple system rewrites the previous state every step.)
				combat.grapple.prev_state = &"mount"
		&"react_head", &"react_body", &"react_misc":
			_react_script(r, b)


## Hit-reaction sequences: one strike per 1.2 s on a fresh blue (health and daze reset before
## each), so each reaction is seen on its own. react_body forces the stun after the body kick
## and a liver shot after the last body hook (direct presets, like the hurt sequences above).
func _react_script(r: Fighter, b: Fighter) -> void:
	var t := _t
	var list: Array = []
	match seq:
		&"react_head":
			list = [[&"jab", false], [&"cross", false], [&"lead_hook", false], [&"rear_hook", false],
				[&"uppercut", false], [&"cross", false]]
		&"react_body":
			list = [[&"jab", true], [&"lead_hook", true], [&"rear_hook", true], [&"body_kick", false],
				[&"lead_hook", true], [&"cross", true]]
		&"react_misc":
			list = [[&"leg_kick", false], [&"leg_kick", false], [&"cross", false], [&"lead_hook", false],
				[&"body_kick", false], [&"jab", false]]
	for i in list.size():
		var at := 0.6 + 1.2 * i
		if _at(at - 0.2):
			b.health.head = 100.0
			b.health.body = 100.0
			b.combat.daze = 0.0
			if seq == &"react_misc":
				var hurt := 40.0 if i == 1 else 100.0
				b.health.leg_l = hurt
				b.health.leg_r = hurt
		if _at(at):
			_strike(r, list[i][0], list[i][1])
	if seq == &"react_misc":
		b.commands.block = t > 2.9 and t < 6.6
	var c := b.combat
	if seq == &"react_body" and c.last_hit_age < 0.02 and c.last_hit_zone == &"body" and not c.last_hit_blocked:
		if c.last_hit_strike == &"body_kick" and c.stun <= 0.0 and c.body_hurt <= 0.0:
			c.stun_len = 0.5
			c.stun = 0.5
		elif c.last_hit_strike == &"lead_hook" and t > 5.0 and c.body_hurt <= 0.0:
			c.last_hit_liver = true
			c.body_hurt = DamageSystem.BODY_HURT_TIME
			c.body_hurt_cooldown = DamageSystem.BODY_HURT_COOLDOWN


## Wrestler (red) takes the BJJ fighter (blue) down and climbs the ladder to the choke.
## force_roll = 0 makes every attempt succeed, so the chain is the same every run.
func _grapple_script(r: Fighter, b: Fighter) -> void:
	var g := combat.grapple
	var t := _t
	if _at(0.6):
		r.commands.grapple = &"takedown"
	if g.state == &"" or g.state == &"takedown" or g.state == &"standup":
		return
	if g.action_of(0) != &"" or g.action_of(1) != &"":
		return
	# One command every 0.9 s once the state has settled.
	if g.state_time < 0.7:
		return
	var key := int(t / 0.9)
	if _flags.get(&"last", -1) == key:
		return
	_flags[&"last"] = key
	match g.state:
		&"guard", &"half_guard", &"side_control":
			r.commands.grapple = &"advance"
		&"mount":
			var n: int = _flags.get(&"gnp", 0)
			if n < 4:
				_flags[&"gnp"] = n + 1
				r.commands.strike = [&"jab", &"cross", &"lead_hook", &"cross"][n]
			else:
				r.commands.grapple = &"advance"
		&"back":
			r.commands.grapple = &"advance"


# -----------------------------------------------------------------------------
# Before / after comparison
# -----------------------------------------------------------------------------

func _compare() -> void:
	var dir := ProjectSettings.globalize_path(OUT_DIR)
	var list: Array[StringName] = SEQS.duplicate()
	if seq != &"all":
		list = [seq]
	for s in list:
		var pairs := 0
		var tw := 480
		var th := 270
		var sheet := Image.create(tw * 4, th * (FRAMES / 2), false, Image.FORMAT_RGB8)
		for i in FRAMES:
			for k in 2:
				var p := dir.path_join("%s_%s_f%02d.png" % [_tag_a if k == 0 else _tag_b, s, i])
				if not FileAccess.file_exists(p):
					continue
				var img := Image.load_from_file(p)
				img.convert(Image.FORMAT_RGB8)
				img.resize(tw, th, Image.INTERPOLATE_BILINEAR)
				var col := (i % 2) * 2 + k
				sheet.blit_rect(img, Rect2i(0, 0, tw, th), Vector2i(col * tw, (i / 2) * th))
				pairs += 1
		var out := dir.path_join("compare_%s.png" % s) if _tag_a == "before" and _tag_b == "after" \
				else dir.path_join("compare_%s_%s_%s.png" % [_tag_a, _tag_b, s])
		sheet.save_png(out)
		print("loops: wrote ", out, " (", pairs, " frames)")
	get_tree().quit()
