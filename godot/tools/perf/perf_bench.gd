extends SceneTree
## Headless CPU micro-benchmarks for the Phase 5/6/7 systems (no rendering).
##   Godot_v4.8-stable_win64_console.exe --headless --path godot --script res://tools/perf/perf_bench.gd
##   optional: -- --only=combat|grapple|audio|anim  --steps=N
## Prints µs per step / per call. All numbers are wall clock on the main thread; run it
## several times on a loaded machine and take the minimum.

const DT := 1.0 / 60.0
const GROUND := [&"guard", &"half_guard", &"side_control", &"mount", &"back"]

var _only := ""
var _steps := 6000


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			_only = a.substr(7)
		elif a.begins_with("--steps="):
			_steps = int(a.substr(8))
	_run.call_deferred()


func _run() -> void:
	print("[perf] cpu: %s, threads %d" % [OS.get_processor_name(), OS.get_processor_count()])
	if _only == "" or _only == "combat":
		_bench_combat_standing()
	if _only == "" or _only == "grapple":
		_bench_grapple()
	if _only == "" or _only == "audio":
		await _bench_audio()
	if _only == "" or _only == "anim":
		await _bench_anim()
	if _only == "" or _only == "parts":
		await _bench_anim_parts()
	if _only == "" or _only == "layers":
		await _bench_layers()
	if _only == "" or _only == "menu":
		await _bench_menu()
	quit(0)


# -----------------------------------------------------------------------------
# Combat: standing AI fight (baseline)

static func _top_up(c: Variant) -> void:
	var h: HealthZones = c.health
	if h.head < 40.0 or h.body < 40.0 or minf(h.leg_l, h.leg_r) < 40.0:
		h.reset()
	var s: FighterCombatState = c.combat
	s.daze = 0.0
	s.knockdowns = 0
	s.stamina = maxf(s.stamina, 40.0)


## AIDuel.step split into AI / combat / movement timings (µs accumulated).
func _timed_step(d: AIDuel, acc: PackedFloat64Array) -> void:
	d.time += DT
	var t0 := Time.get_ticks_usec()
	d.ai_a.step(DT, d.a, d.b, d.bounds, d.a.intent, d.combat.fight_over)
	d.ai_b.step(DT, d.b, d.a, d.bounds, d.b.intent, d.combat.fight_over)
	var t1 := Time.get_ticks_usec()
	d.combat.pre_step(DT, d.a, d.b)
	var t2 := Time.get_ticks_usec()
	d.a.movement.step(DT, d.a.intent, d.b.movement.x, d.b.movement.z, d.a.modifiers)
	d.b.movement.step(DT, d.b.intent, d.a.movement.x, d.a.movement.z, d.b.modifiers)
	for i in 2:
		FighterMovement.separate_fighters(d.a.movement, d.b.movement)
		d.bounds.constrain(d.a.movement)
		d.bounds.constrain(d.b.movement)
	var t3 := Time.get_ticks_usec()
	d.combat.post_step(DT, d.a, d.b)
	var t4 := Time.get_ticks_usec()
	acc[0] += t1 - t0
	acc[1] += t2 - t1
	acc[2] += t3 - t2
	acc[3] += t4 - t3


func _report(label: String, acc: PackedFloat64Array, n: int, objs: int, mem: float) -> void:
	print("[perf] %-28s ai %6.2f  combat.pre %6.2f  move %5.2f  combat.post %6.2f  total %6.2f us/step  | objects %+d  static mem %+.1f KB over %d steps" % [
		label, acc[0] / n, acc[1] / n, acc[2] / n, acc[3] / n, (acc[0] + acc[1] + acc[2] + acc[3]) / n, objs, mem / 1024.0, n])


func _bench_combat_standing() -> void:
	for rep in 3:
		var d := AIDuel.new(&"striker", AIStyles.Level.HARD, &"wrestler", AIStyles.Level.HARD, 11 + rep)
		d.combat.grapple.force_roll = 0.99  # takedowns / clinches always fail -> stays standing mostly
		for i in 300:
			_top_up(d.a); _top_up(d.b)
			d.step()
		var acc := PackedFloat64Array([0, 0, 0, 0])
		var o0 := Performance.get_monitor(Performance.OBJECT_COUNT)
		var m0 := Performance.get_monitor(Performance.MEMORY_STATIC)
		var standing := 0
		for i in _steps:
			_top_up(d.a); _top_up(d.b)
			if d.combat.fight_over:
				d.combat.reset(d.a, d.b, i)
			if d.combat.grapple.state == &"":
				standing += 1
			_timed_step(d, acc)
		_report("standing (rep %d, %d%% free)" % [rep, 100 * standing / _steps], acc, _steps,
				int(Performance.get_monitor(Performance.OBJECT_COUNT) - o0), Performance.get_monitor(Performance.MEMORY_STATIC) - m0)


# -----------------------------------------------------------------------------
# Grapple: forced ground states, long ground fight

func _bench_grapple() -> void:
	for mode in [&"ai", &"stuck"]:
		for st: StringName in GROUND:
			var best := INF
			var best_acc := PackedFloat64Array()
			var objs := 0
			var mem := 0.0
			var in_state := 0
			for rep in 3:
				var d := AIDuel.new(&"wrestler", AIStyles.Level.HARD, &"bjj", AIStyles.Level.HARD, 7 + rep) if FighterAttributes.ARCHETYPES.has(&"bjj") \
						else AIDuel.new(&"wrestler", AIStyles.Level.HARD, &"striker", AIStyles.Level.HARD, 7 + rep)
				var g := d.combat.grapple
				# stuck: every roll fails, so the pair stays in the state while both keep
				# trying actions (worst case for the action / strike code paths).
				g.force_roll = 0.99 if mode == &"stuck" else -1.0
				d.a.movement.reset(0.0, 0.0, 0.0)
				d.b.movement.reset(0.0, 0.8, PI)
				g.debug_enter(st, 0, d.a, d.b)
				for i in 120:
					d.step()
				var acc := PackedFloat64Array([0, 0, 0, 0])
				var o0 := Performance.get_monitor(Performance.OBJECT_COUNT)
				var m0 := Performance.get_monitor(Performance.MEMORY_STATIC)
				var n_in := 0
				for i in _steps:
					_top_up(d.a); _top_up(d.b)
					if d.combat.fight_over:
						d.combat.reset(d.a, d.b, i)
					if not g.on_ground() and g.state != &"takedown" and g.state != &"standup":
						g.debug_enter(st, i % 2, d.a, d.b)
					if g.on_ground():
						n_in += 1
					_timed_step(d, acc)
				var tot := acc[0] + acc[1] + acc[2] + acc[3]
				if tot < best:
					best = tot
					best_acc = acc
					objs = int(Performance.get_monitor(Performance.OBJECT_COUNT) - o0)
					mem = Performance.get_monitor(Performance.MEMORY_STATIC) - m0
					in_state = n_in
			_report("%s %s (%d%% ground)" % [mode, st, 100 * in_state / _steps], best_acc, _steps, objs, mem)
	# Isolated GrappleSystem pre/post only (no AI, no strike machines), mount, stuck.
	var d2 := AIDuel.new(&"wrestler", AIStyles.Level.HARD, &"striker", AIStyles.Level.HARD, 3)
	var g2 := d2.combat.grapple
	g2.force_roll = 0.99
	g2.debug_enter(&"mount", 0, d2.a, d2.b)
	var cmds := [&"", &"advance", &"", &"", &"clinch", &"", &"takedown", &""]
	var strikes := [&"", &"jab", &"", &"cross", &"", &"", &"lead_hook", &""]
	var t_pre := 0
	var t_post := 0
	for i in _steps * 4:
		d2.a.commands.grapple = cmds[i % 8]
		d2.b.commands.grapple = cmds[(i + 3) % 8]
		d2.a.commands.strike = strikes[i % 8]
		_top_up(d2.a); _top_up(d2.b)
		if not g2.on_ground():
			g2.debug_enter(&"mount", i % 2, d2.a, d2.b)
		var t0 := Time.get_ticks_usec()
		g2.pre_step(DT, d2.a, d2.b)
		var t1 := Time.get_ticks_usec()
		g2.post_step(DT, d2.a, d2.b)
		t_pre += t1 - t0
		t_post += Time.get_ticks_usec() - t1
		d2.combat.events.clear()
	print("[perf] GrappleSystem isolated (mount, scripted cmds): pre_step %.2f us  post_step %.2f us  per step" % [
		float(t_pre) / (_steps * 4), float(t_post) / (_steps * 4)])


# -----------------------------------------------------------------------------
# Audio

func _bench_audio() -> void:
	# Synchronous synthesis (what the worker thread does).
	for rep in 2:
		var bank := AudioBank.new()
		var t0 := Time.get_ticks_usec()
		bank.build()
		print("[perf] AudioBank.build() synchronous: %.0f ms (rep %d)" % [(Time.get_ticks_usec() - t0) / 1000.0, rep])
	# Per-sound render cost (top 6).
	var costs := []
	var b2 := AudioBank.new()
	for sound: StringName in AudioBank.SPECS:
		var t0 := Time.get_ticks_usec()
		for v in int(AudioBank.SPECS[sound].variants):
			b2.render(sound, v)
		costs.append([Time.get_ticks_usec() - t0, sound])
	costs.sort_custom(func(x: Array, y: Array) -> bool: return x[0] > y[0])
	var top := ""
	for k in mini(8, costs.size()):
		top += "%s %.0f ms, " % [costs[k][1], costs[k][0] / 1000.0]
	print("[perf] AudioBank render (all variants), most expensive: ", top)

	# Async setup in the tree: main thread cost of setup() and of the frame that finishes it.
	var fa := FightAudio.new()
	root.add_child(fa)
	var t0 := Time.get_ticks_usec()
	fa.setup(0, true)
	var setup_us := Time.get_ticks_usec() - t0
	var frames := 0
	var worst := 0
	var start := Time.get_ticks_usec()
	var last := start
	while not fa.is_ready() and frames < 100000:
		await process_frame
		var now := Time.get_ticks_usec()
		worst = maxi(worst, now - last)
		last = now
		frames += 1
	print("[perf] FightAudio.setup(0, true): main thread %.2f ms; ready after %.0f ms / %d frames; worst frame %.2f ms (includes _finish_setup)" % [
		setup_us / 1000.0, (Time.get_ticks_usec() - start) / 1000.0, frames, worst / 1000.0])
	# _finish_setup alone (create players + reset) on a second instance with a built bank.
	var fb := FightAudio.new()
	fb.bank = fa.bank
	root.add_child(fb)
	t0 = Time.get_ticks_usec()
	fb.setup(1, false)
	print("[perf] FightAudio.setup() with a prebuilt bank (players + buses): %.2f ms, pool %d" % [(Time.get_ticks_usec() - t0) / 1000.0, fb.pool_size()])
	fb.queue_free()

	# Per-event cost.
	var types := [&"hit", &"blocked", &"hit", &"takedown", &"sweep", &"rocked", &"body_hurt", &"knockdown", &"clinch", &"position"]
	var strikes := [&"jab", &"cross", &"leg_kick", &"head_kick", &"g_punch", &"knee"]
	var evs: Array[CombatEvent] = []
	for i in 64:
		var e := CombatEvent.new()
		e.type = types[i % types.size()]
		e.strike = strikes[i % strikes.size()]
		e.attacker = i % 2
		e.damage = float((i * 7) % 18)
		e.zone = [&"head", &"body", &"leg_l"][i % 3]
		e.position = Vector3(0.1 * (i % 5), 1.4, 0.0)
		evs.append(e)
	var pos := PackedVector3Array([Vector3(-0.5, 0, 0), Vector3(0.5, 0, 0)])
	for rep in 3:
		var n := 20000
		var o0 := Performance.get_monitor(Performance.OBJECT_COUNT)
		t0 = Time.get_ticks_usec()
		for i in n:
			fa.on_combat_event(evs[i % evs.size()], pos)
		var dt_us := Time.get_ticks_usec() - t0
		print("[perf] FightAudio.on_combat_event: %.2f us/event (mixed types, %d calls, objects %+d)" % [
			float(dt_us) / n, n, int(Performance.get_monitor(Performance.OBJECT_COUNT) - o0)])
		for k in 10:
			await process_frame
		print("[perf]   objects after 10 frames: %+d" % int(Performance.get_monitor(Performance.OBJECT_COUNT) - o0))
	var hit := evs[0]
	t0 = Time.get_ticks_usec()
	for i in 20000:
		fa.on_combat_event(hit, pos)
	print("[perf] FightAudio.on_combat_event(hit only): %.2f us/event" % [(Time.get_ticks_usec() - t0) / 20000.0])
	t0 = Time.get_ticks_usec()
	for i in 20000:
		fa._process(DT)
	print("[perf] FightAudio._process: %.2f us/frame" % [(Time.get_ticks_usec() - t0) / 20000.0])
	fa.queue_free()
	await process_frame


# -----------------------------------------------------------------------------
# Animation: real Fighter nodes (skeleton + rig), driven like Game

func _bench_anim() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var red := Fighter.new()
	red.setup(FighterAttributes.ARCHETYPES[&"striker"], &"red")
	var blue := Fighter.new()
	blue.setup(FighterAttributes.ARCHETYPES[&"wrestler"], &"blue")
	holder.add_child(red)
	holder.add_child(blue)
	var combat := CombatSystem.new()
	var bounds := OctagonBounds.new(Arena.CAGE_INRADIUS)
	var ai_r := AIController.new(&"striker", AIStyles.Level.HARD, 5)
	var ai_b := AIController.new(&"wrestler", AIStyles.Level.HARD, 6)
	combat.reset(red, blue, 1)
	red.movement.reset(-0.6, 0.0, PI / 2.0)
	blue.movement.reset(0.6, 0.0, -PI / 2.0)
	await process_frame

	var cases := [&"", &"clinch"] + GROUND
	for st: StringName in cases:
		var best := INF
		var best_parts := []
		for rep in 3:
			combat.reset(red, blue, 1 + rep)
			red.movement.reset(-0.5, 0.0, PI / 2.0)
			blue.movement.reset(0.5, 0.0, -PI / 2.0)
			combat.grapple.force_roll = 0.99 if st != &"" else 0.99
			if st != &"":
				combat.grapple.debug_enter(st, 0, red, blue)
			var n := 1200
			var t_render := 0
			var t_anim := 0
			var t_rig := 0
			var t_gpose := 0
			var scratch := FighterPose.new()
			var anim := CombatAnimState.new()
			for i in n:
				for f: Fighter in [red, blue]:
					_top_up(f)
				if combat.fight_over:
					combat.reset(red, blue, i)
				if st != &"" and combat.grapple.state != st and combat.grapple.state != &"takedown":
					combat.grapple.debug_enter(st, 0, red, blue)
				ai_r.step(DT, red, blue, bounds, red.intent, combat.fight_over)
				ai_b.step(DT, blue, red, bounds, blue.intent, combat.fight_over)
				combat.pre_step(DT, red, blue)
				red.fixed_update(DT, blue)
				blue.fixed_update(DT, red)
				FighterMovement.separate_fighters(red.movement, blue.movement)
				bounds.constrain(red.movement)
				bounds.constrain(blue.movement)
				combat.post_step(DT, red, blue)
				# One render frame per physics step (60 FPS case).
				for f: Fighter in [red, blue]:
					var t0 := Time.get_ticks_usec()
					f.render_update(1.0, DT)
					t_render += Time.get_ticks_usec() - t0
					# Breakdown: animator.update alone (re-run, same inputs) and rig.apply alone.
					var an := f.visual.animator
					f.combat.get_anim_state(anim, 1.0)
					anim.opp_valid = false
					t0 = Time.get_ticks_usec()
					an.rig.apply(an.pose)
					t_rig += Time.get_ticks_usec() - t0
					if anim.grapple != &"":
						t0 = Time.get_ticks_usec()
						an.grapples.evaluate(anim, scratch, an._time, false)
						an.grapples.ground_layers(anim, scratch, 1.0, an._time, DT)
						t_gpose += Time.get_ticks_usec() - t0
			var per := float(t_render) / (2 * n)
			if per < best:
				best = per
				best_parts = [float(t_rig) / (2 * n), float(t_gpose) / (2 * n)]
		print("[perf] anim %-13s render_update %6.1f us/fighter/frame  (rig.apply %5.1f, GrapplePoses.evaluate+ground_layers %5.1f)" % [
			"standing" if st == &"" else st, best, best_parts[0], best_parts[1]])
	holder.queue_free()
	await process_frame


# -----------------------------------------------------------------------------
# Animation layer breakdown (standing, one fighter): each FighterAnimator stage timed on its
# own with the current pose / anim state. Private methods are called by name, so a renamed
# stage is skipped instead of breaking the run.

func _bench_anim_parts() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var red := Fighter.new()
	red.setup(FighterAttributes.ARCHETYPES[&"striker"], &"red")
	var blue := Fighter.new()
	blue.setup(FighterAttributes.ARCHETYPES[&"wrestler"], &"blue")
	holder.add_child(red)
	holder.add_child(blue)
	red.movement.reset(-0.6, 0.0, PI / 2.0)
	blue.movement.reset(0.6, 0.0, -PI / 2.0)
	await process_frame
	var an: FighterAnimator = red.visual.animator
	var anim := CombatAnimState.new()
	red.combat.get_anim_state(anim, 1.0)
	var p := an.pose
	var n := 20000
	var stages := [
		["pose.assign(stance)", func() -> void: p.assign(an.lib.stance)],
		["pose.add_delta", func() -> void: p.add_delta(an.lib.stance, an.lib.block, 0.0001)],
		["_build_strike", func() -> void: an.call(&"_build_strike", DT, anim)],
		["_locomotion", func() -> void: an.call(&"_locomotion", DT, 0.5, p)],
		["_idle", func() -> void: an.call(&"_idle", p, 1.0)],
		["_hit", func() -> void: an.call(&"_hit", DT, p, anim)],
		["_damage", func() -> void: an.call(&"_damage", p, anim)],
		["_celebrate", func() -> void: an.call(&"_celebrate", DT, p, anim)],
		["_secondary", func() -> void: an.call(&"_secondary", DT, p)],
		["rig.apply", func() -> void: an.rig.apply(p)],
		["animator.update (all)", func() -> void: an.update(DT, 0.5, 0.0, anim)],
		["combat.get_anim_state", func() -> void: red.combat.get_anim_state(anim, 1.0)],
		["Fighter.render_update", func() -> void: red.render_update(1.0, DT)],
	]
	for st: Array in stages:
		var name: String = st[0]
		var parts := name.split(".")
		if name.begins_with("_") and not an.has_method(StringName(name)):
			print("[perf] anim part %-24s (missing)" % name)
			continue
		var c: Callable = st[1]
		var best := INF
		for rep in 3:
			var t0 := Time.get_ticks_usec()
			for i in n:
				c.call()
			best = minf(best, float(Time.get_ticks_usec() - t0) / n)
		print("[perf] anim part %-24s %6.2f us/call" % [name, best])
	holder.queue_free()
	await process_frame


# -----------------------------------------------------------------------------
# Menu: CPU cost of the title screen in the tree (process + input-free idle)

func _bench_menu() -> void:
	var frames := 600
	for mode in [&"none", &"title_open", &"hidden"]:
		var m: MainMenu = null
		if mode != &"none":
			m = MainMenu.new()
			m.apply_saved_settings = false
			root.add_child(m)
			await process_frame
			if mode == &"title_open":
				m.show_title()
			else:
				m.hide_all()
		for i in 60:
			await process_frame
		var t0 := Time.get_ticks_usec()
		for i in frames:
			await process_frame
		var per := float(Time.get_ticks_usec() - t0) / frames
		var t1 := Time.get_ticks_usec()
		if m:
			for i in 20000:
				m._process(DT)
		print("[perf] menu %-11s headless frame %.1f us (dummy renderer)  MainMenu._process %.2f us" % [
			mode, per, float(Time.get_ticks_usec() - t1) / 20000.0 if m else 0.0])
		if m:
			m.queue_free()
			await process_frame


## Cost of the newer layers in the real fight loop (AI vs AI, standing and every grapple
## state), per frame at 60 Hz: sim tick, HurtProxy.evaluate (both fighters, isolated
## instance, same inputs), Fighter.render_update (animator + rig), HitReactions.evaluate
## (isolated instance, same inputs), BodyCollision.resolve (both fighters), plus objects and
## static memory over the run (allocations that live past a frame).
func _bench_layers() -> void:
	var holder := Node3D.new()
	root.add_child(holder)
	var red := Fighter.new()
	red.setup(FighterAttributes.ARCHETYPES[&"striker"], &"red")
	var blue := Fighter.new()
	blue.setup(FighterAttributes.ARCHETYPES[&"wrestler"], &"blue")
	holder.add_child(red)
	holder.add_child(blue)
	var combat := CombatSystem.new()
	var bounds := OctagonBounds.new(Arena.CAGE_INRADIUS)
	var ai_r := AIController.new(&"striker", AIStyles.Level.HARD, 5)
	var ai_b := AIController.new(&"wrestler", AIStyles.Level.HARD, 6)
	var proxy := HurtProxy.new()
	var hr := HitReactions.new()
	hr.setup(red.visual.animator.lib)
	var bc := BodyCollision.new()
	bc.measure_after = false
	var anim := CombatAnimState.new()
	await process_frame
	print("[perf] layers: us per frame (60 Hz, one render per tick), best of 3 runs of 1200 frames")
	print("[perf] layers  %-12s %7s %7s %7s %7s %7s %7s %8s %9s" % ["case", "sim", "hurtpx", "render", "hitreac", "bodycol", "anim+bc", "objects", "static KB"])
	var cases := [&"", &"clinch"] + GROUND
	for st: StringName in cases:
		var best := [INF, 0.0, 0.0, 0.0, 0.0, 0, 0.0]
		for rep in 3:
			combat.reset(red, blue, 1 + rep)
			red.movement.reset(-0.5, 0.0, PI / 2.0)
			blue.movement.reset(0.5, 0.0, -PI / 2.0)
			combat.grapple.force_roll = 0.99
			if st != &"":
				combat.grapple.debug_enter(st, 0, red, blue)
			var n := 1200
			var t_sim := 0
			var t_px := 0
			var t_ren := 0
			var t_hr := 0
			var t_bc := 0
			# Warm-up frame, then count objects / static memory over the run.
			var o0 := 0
			var m0 := 0.0
			for i in n + 1:
				if i == 1:
					o0 = int(Performance.get_monitor(Performance.OBJECT_COUNT))
					m0 = Performance.get_monitor(Performance.MEMORY_STATIC)
				for f: Fighter in [red, blue]:
					_top_up(f)
				if combat.fight_over:
					combat.reset(red, blue, i)
				if st != &"" and combat.grapple.state != st and combat.grapple.state != &"takedown":
					combat.grapple.debug_enter(st, 0, red, blue)
				var t0 := Time.get_ticks_usec()
				ai_r.step(DT, red, blue, bounds, red.intent, combat.fight_over)
				ai_b.step(DT, blue, red, bounds, blue.intent, combat.fight_over)
				combat.pre_step(DT, red, blue)
				red.fixed_update(DT, blue)
				blue.fixed_update(DT, red)
				FighterMovement.separate_fighters(red.movement, blue.movement)
				bounds.constrain(red.movement)
				bounds.constrain(blue.movement)
				combat.post_step(DT, red, blue)
				var t1 := Time.get_ticks_usec()
				proxy.evaluate(red, blue)
				proxy.evaluate(blue, red)
				var t2 := Time.get_ticks_usec()
				red.render_update(1.0, DT)
				blue.render_update(1.0, DT)
				var t3 := Time.get_ticks_usec()
				red.combat.get_anim_state(anim, 1.0)
				var t4 := Time.get_ticks_usec()
				hr.evaluate(DT, anim, 1.0)
				blue.combat.get_anim_state(anim, 1.0)
				hr.evaluate(DT, anim, 1.0)
				var t5 := Time.get_ticks_usec()
				bc.resolve(red.visual, blue.visual, DT)
				var t6 := Time.get_ticks_usec()
				if i >= 1:
					t_sim += t1 - t0
					t_px += t2 - t1
					t_ren += t3 - t2
					t_hr += t5 - t4
					t_bc += t6 - t5
			var objs := int(Performance.get_monitor(Performance.OBJECT_COUNT)) - o0
			var mem := (Performance.get_monitor(Performance.MEMORY_STATIC) - m0) / 1024.0
			var sim := float(t_sim) / n
			if sim + float(t_ren + t_bc) / n < best[0] + best[2] + best[4]:
				best = [sim, float(t_px) / n, float(t_ren) / n, float(t_hr) / n, float(t_bc) / n, objs, mem]
		print("[perf] layers  %-12s %7.1f %7.1f %7.1f %7.1f %7.1f %7.1f %8d %9.1f" % ["standing" if st == &"" else String(st),
			best[0], best[1], best[2], best[3], best[4], best[2] + best[4], best[5], best[6]])
	holder.queue_free()
	await process_frame
