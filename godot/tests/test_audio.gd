extends TestCase
## FightAudio / AudioBank: every synthesized sound is clean, the events all map to sounds,
## and playing sounds never allocates new players.

const EVENT_TYPES := [&"hit", &"blocked", &"rocked", &"body_hurt", &"knockdown", &"ko", &"tko",
	&"clinch", &"clinch_break", &"takedown", &"sprawl", &"stuffed", &"position", &"sweep",
	&"standup", &"choke", &"choke_escape", &"submission", &"denied", &"held"]
const STRIKES := [&"jab", &"cross", &"lead_hook", &"rear_hook", &"uppercut", &"leg_kick",
	&"body_kick", &"head_kick", &"g_punch", &"g_elbow", &"g_body", &"g_up_punch", &"knee", &"short_punch",
		&"c_elbow"]
const ZONES := [&"head", &"body", &"legs"]

static var _bank: AudioBank


static func _shared_bank() -> AudioBank:
	if _bank == null:
		_bank = AudioBank.new()
		_bank.build()
		print("    AudioBank.build: %.0f ms" % _bank.build_ms)
	return _bank


func test_every_sound_renders_clean() -> void:
	var bank := AudioBank.new()
	for sound: StringName in AudioBank.SPECS:
		var spec: Dictionary = AudioBank.SPECS[sound]
		for v in int(spec.variants):
			var b := bank.render(sound, v)
			var label := "%s_%d" % [sound, v]
			assert_false(AudioSynth.has_nan(b), label + " NaN/inf")
			var p := AudioSynth.peak(b)
			assert_true(p <= 1.0, "%s peak %.3f" % [label, p])
			assert_true(p > 0.5, "%s is (nearly) silent: peak %.3f" % [label, p])
			assert_eq(b.size(), int(roundf(float(spec.len) * float(spec.rate))), label + " length")


func test_streams_have_expected_format() -> void:
	var bank := _shared_bank()
	for sound: StringName in AudioBank.SPECS:
		var spec: Dictionary = AudioBank.SPECS[sound]
		assert_eq(bank.variant_count(sound), int(spec.variants), String(sound))
		for v in bank.variant_count(sound):
			var w := bank.get_stream(sound, v)
			var stereo: bool = spec.get("stereo", false)
			assert_eq(w.mix_rate, int(spec.rate), String(sound))
			assert_eq(w.stereo, stereo, String(sound))
			assert_eq(w.data.size(), AudioBank.frames_of(sound) * (4 if stereo else 2), String(sound) + " bytes")
			assert_near(w.get_length(), float(spec.len), 0.001, String(sound) + " length")
			var loops: bool = spec.get("loop", false)
			assert_eq(w.loop_mode == AudioStreamWAV.LOOP_FORWARD, loops, String(sound) + " loop")


func test_rendering_is_deterministic_and_variants_differ() -> void:
	var a := AudioBank.new()
	var b := AudioBank.new()
	for sound: StringName in [&"punch_head", &"kick_leg", &"crowd_ooh"]:
		assert_true(a.render(sound, 0) == b.render(sound, 0), String(sound) + " same seed, same sound")
		assert_false(a.render(sound, 0) == a.render(sound, 1), String(sound) + " variants differ")


func test_crowd_beds_loop_without_a_seam() -> void:
	var bank := AudioBank.new()
	for sound: StringName in [&"crowd_calm", &"crowd_hype"]:
		var b := bank.render(sound, 0)
		var mean_step := 0.0
		for i in range(1, b.size()):
			mean_step += absf(b[i] - b[i - 1])
		mean_step /= b.size() - 1
		var seam := absf(b[0] - b[b.size() - 1])
		assert_true(seam < mean_step * 6.0, "%s seam %.4f vs mean step %.4f" % [sound, seam, mean_step])


func test_every_event_type_maps_to_a_sound() -> void:
	var fa := FightAudio.new()
	var e := CombatEvent.new()
	for t: StringName in EVENT_TYPES:
		e.type = t
		var s := fa.primary_sound(e)
		assert_ne(s, &"", "event %s" % t)
		assert_true(AudioBank.SPECS.has(s), "event %s -> unknown sound %s" % [t, s])
	for strike: StringName in STRIKES:
		for zone: StringName in ZONES:
			for t: StringName in [&"hit", &"blocked"]:
				e.type = t
				e.strike = strike
				e.zone = zone
				var s := fa.primary_sound(e)
				assert_true(AudioBank.SPECS.has(s), "%s %s %s -> %s" % [t, strike, zone, s])
	fa.free()


func test_impact_mapping_by_zone_and_strike() -> void:
	assert_eq(FightAudio.impact_for(&"jab", &"head", 3.0, false), &"punch_head")
	assert_eq(FightAudio.impact_for(&"rear_hook", &"head", 11.0, false), &"punch_head_heavy")
	assert_eq(FightAudio.impact_for(&"jab", &"head", 3.0, true), &"punch_head_heavy")
	assert_eq(FightAudio.impact_for(&"cross", &"body", 6.0, false), &"punch_body")
	assert_eq(FightAudio.impact_for(&"leg_kick", &"legs", 6.0, false), &"kick_leg")
	assert_eq(FightAudio.impact_for(&"body_kick", &"body", 9.0, false), &"kick_body")
	assert_eq(FightAudio.impact_for(&"head_kick", &"head", 14.0, false), &"kick_head")
	assert_eq(FightAudio.impact_for(&"g_elbow", &"head", 8.0, false), &"gnp_thud")
	assert_eq(FightAudio.impact_for(&"knee", &"body", 7.0, false), &"knee")
	var fa := FightAudio.new()
	var e := CombatEvent.new()
	e.type = &"blocked"
	e.strike = &"cross"
	assert_eq(fa.primary_sound(e), &"block_glove")
	e.strike = &"head_kick"
	assert_eq(fa.primary_sound(e), &"block_kick")
	fa.free()


func test_pool_does_not_grow_per_event() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var fa := FightAudio.new()
	fa.bank = _shared_bank()  # skip a second synthesis
	root.add_child(fa)
	fa.setup(7)
	assert_true(fa.is_ready(), "ready after a synchronous setup")
	var children := fa.get_child_count()
	assert_eq(fa.pool_size(), FightAudio.POOL_SIZE)
	var positions := PackedVector3Array([Vector3(-1.0, 0.0, 0.0), Vector3(1.0, 0.0, 0.0)])
	var e := CombatEvent.new()
	e.position = Vector3(0.0, 1.5, 0.0)
	fa.bell(1)
	for round_i in 12:
		for t: StringName in EVENT_TYPES:
			e.type = t
			e.attacker = round_i % 2 if t != &"standup" else -1
			e.strike = STRIKES[round_i % STRIKES.size()]
			e.zone = ZONES[round_i % ZONES.size()]
			e.damage = float(round_i)
			fa.on_combat_event(e, positions)
		fa.whoosh(Vector3.ZERO, round_i % 2 == 0, round_i % 3 == 0)
		fa.set_crowd_hype(float(round_i) / 12.0)
		fa._process(0.1)
	fa.bell(3)
	assert_eq(fa.get_child_count(), children, "no players added per event")
	assert_eq(fa.pool_size(), FightAudio.POOL_SIZE)
	assert_true(fa.play_count > EVENT_TYPES.size() * 12, "events started sounds (%d)" % fa.play_count)
	fa.reset()
	assert_eq(fa.play_count, 0)
	root.remove_child(fa)
	fa.free()


func test_buses_are_created_once() -> void:
	FightAudio.ensure_buses()
	FightAudio.ensure_buses()
	var sfx := AudioServer.get_bus_index(FightAudio.SFX_BUS)
	var crowd := AudioServer.get_bus_index(FightAudio.CROWD_BUS)
	assert_true(sfx > 0 and crowd > 0, "SFX and Crowd buses")
	assert_eq(AudioServer.get_bus_send(sfx), &"Master")
	assert_eq(AudioServer.get_bus_send(crowd), &"Master")
	var master := AudioServer.get_bus_index(&"Master")
	var limiters := 0
	var comps := 0
	for k in AudioServer.get_bus_effect_count(master):
		var fx := AudioServer.get_bus_effect(master, k)
		if fx is AudioEffectHardLimiter:
			limiters += 1
		elif fx is AudioEffectCompressor:
			comps += 1
	assert_eq(limiters, 1, "one limiter on Master")
	assert_eq(comps, 1, "one compressor on Master")


func test_async_setup_finishes_and_rings_the_pending_bell() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	var fa := FightAudio.new()
	root.add_child(fa)
	fa.setup(3, true)
	assert_false(fa.is_ready(), "not ready while synthesizing")
	fa.bell(1)  # remembered
	var e := CombatEvent.new()
	fa.on_combat_event(e)  # silently ignored
	while not WorkerThreadPool.is_group_task_completed(fa._task):
		OS.delay_msec(5)
	fa._process(0.016)
	assert_true(fa.is_ready(), "ready after the thread finished")
	assert_eq(fa.pool_size(), FightAudio.POOL_SIZE)
	assert_eq(fa.last_sound, &"bell_single", "pending bell rang")
	root.remove_child(fa)
	fa.free()


func test_parallel_build_matches_serial_render() -> void:
	var bank := _shared_bank()
	var serial := AudioBank.new()
	for sound: StringName in [&"crowd_hype", &"punch_head", &"bell_triple", &"crowd_roar"]:
		for v in bank.variant_count(sound):
			var spec: Dictionary = AudioBank.SPECS[sound]
			var buf := serial.render(sound, v)
			var w := AudioSynth.to_wav(buf, int(spec.rate), spec.get("loop", false), (buf.size() / 2) if spec.get("stereo", false) else 0)
			assert_true(w.data == bank.get_stream(sound, v).data, "%s_%d same bytes in any job order" % [sound, v])


func test_quitting_during_async_setup_cancels_quickly() -> void:
	var fa := FightAudio.new()
	fa.setup(0, true)
	var bank := fa.bank
	OS.delay_msec(50)
	var t0 := Time.get_ticks_msec()
	fa.free()  # quitting: PREDELETE (and EXIT_TREE in game) cancels and waits for running jobs only
	var waited := Time.get_ticks_msec() - t0
	print("    cancel wait: %d ms" % waited)
	assert_true(waited < 1500, "cancel waited %d ms" % waited)
	assert_true(bank.cancelled, "build cancelled")
	assert_true(bank.streams.is_empty(), "nothing half-built is kept")


# ------------------------------------------------------------------ swoosh / near miss

## Runs a strike of fighter a against b (b at distance d, facing a) for `steps` fixed steps,
## feeding the events to FightAudio and then the WhiffTracker, like Game._physics_process.
func _swing_fight(strike: StringName, d: float, fa: FightAudio, tr: WhiffTracker, steps := 50) -> int:
	var sys := CombatSystem.new()
	var a := TestCombatant.new()
	var b := TestCombatant.new()
	a.movement.reset(0, 0, 0)
	b.movement.reset(0, d, PI)
	sys.reset(a, b)
	a.commands.strike = strike
	var contacts := 0
	for i in steps:
		sys.pre_step(1.0 / 60.0, a, b)
		sys.post_step(1.0 / 60.0, a, b)
		a.commands.strike = &""
		for e: CombatEvent in sys.events:
			if e.type == &"hit" or e.type == &"blocked":
				contacts += 1
			if fa != null:
				fa.on_combat_event(e)
		tr.step(0, a, b, fa)
		tr.step(1, b, a, fa)
	return contacts


func _audio_off_tree() -> FightAudio:
	var fa := FightAudio.new()
	fa.bank = _shared_bank()
	fa.setup(1)
	return fa


func test_far_miss_swooshes_once_without_ooh() -> void:
	var fa := _audio_off_tree()
	var tr := WhiffTracker.new()
	assert_eq(_swing_fight(&"jab", 2.0, fa, tr), 0, "no contact at 2 m")
	assert_eq(tr.swings, 1, "one swoosh at the active phase")
	assert_eq(tr.whiffs, 1)
	assert_eq(tr.near_misses, 0, "gap %.2f m is not a near miss" % tr.last_gap)
	assert_true(tr.last_gap > WhiffTracker.NEAR_MISS)
	assert_eq(fa.swings_cut, 0)
	fa.free()


func test_close_miss_is_a_near_miss() -> void:
	var fa := _audio_off_tree()
	var tr := WhiffTracker.new()
	assert_eq(_swing_fight(&"jab", 1.35, fa, tr), 0, "the jab falls just short")
	assert_eq(tr.whiffs, 1)
	assert_true(tr.last_gap > 0.0 and tr.last_gap <= WhiffTracker.NEAR_MISS, "gap %.3f m" % tr.last_gap)
	assert_eq(tr.near_misses, 1)
	assert_eq(fa.last_sound, &"crowd_ooh", "the crowd reacts")
	fa.free()


func test_kick_whiff_uses_the_kick_swoosh() -> void:
	var fa := _audio_off_tree()
	var tr := WhiffTracker.new()
	assert_eq(_swing_fight(&"head_kick", 2.6, fa, tr, 80), 0)
	assert_eq(tr.swings, 1)
	assert_eq(tr.whiffs, 1)
	assert_eq(fa.last_sound, &"whoosh_kick")
	fa.free()


func test_no_swoosh_over_a_landed_or_blocked_strike() -> void:
	for blocked: bool in [false, true]:
		var fa := _audio_off_tree()
		var tr := WhiffTracker.new()
		var sys := CombatSystem.new()
		var a := TestCombatant.new()
		var b := TestCombatant.new()
		a.movement.reset(0, 0, 0)
		b.movement.reset(0, 1.0, PI)
		sys.reset(a, b)
		a.commands.strike = &"cross"
		var contacts := 0
		for i in 50:
			b.commands.block = blocked
			sys.pre_step(1.0 / 60.0, a, b)
			sys.post_step(1.0 / 60.0, a, b)
			a.commands.strike = &""
			for e: CombatEvent in sys.events:
				if e.type == &"hit" or e.type == &"blocked":
					contacts += 1
					assert_eq(e.type, &"blocked" if blocked else &"hit")
				fa.on_combat_event(e)
			tr.step(0, a, b, fa)
			tr.step(1, b, a, fa)
		assert_eq(contacts, 1, "blocked %s" % blocked)
		assert_eq(tr.whiffs, 0, "a connecting strike is no whiff")
		# Every swoosh that started was cut by the contact (or never started).
		print("    blocked %s: swooshes started %d, cut %d" % [blocked, tr.swings, fa.swings_cut])
		assert_eq(tr.swings, fa.swings_cut, "blocked %s: swings %d cut %d" % [blocked, tr.swings, fa.swings_cut])
		fa.free()
