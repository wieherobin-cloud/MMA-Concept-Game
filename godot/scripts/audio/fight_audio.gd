class_name FightAudio
extends Node
## Fight sound: impacts, whooshes, falls, grappling foley, breaths, ring bell and the crowd.
## All sounds are synthesized at setup() by AudioBank (no sample files, deterministic).
##
##   var audio := FightAudio.new(); add_child(audio); audio.setup()
##   audio.on_combat_event(e, positions)   # positions = [fighter a floor pos, fighter b floor pos]
##   audio.set_crowd_hype(h)               # 0..1, every frame (smoothed here)
##   audio.bell(1) at the start, audio.bell(3) at the end; audio.whoosh(pos) on a miss
##   audio.reset() on a rematch
##
## Impacts play on a fixed pool of AudioStreamPlayer3D (POOL_SIZE, oldest voice stolen), so
## an event allocates nothing. The crowd is two looping 2D beds (calm / hyped, crossfaded by
## hype) plus one-shot roars and "ooh"s on the Crowd bus. Buses are created at runtime:
## Master (compressor + limiter), SFX (light arena reverb) and Crowd.

const POOL_SIZE := 16
const CROWD_ONESHOTS := 3
const SFX_BUS := &"SFX"
const CROWD_BUS := &"Crowd"
const HEAD_HEIGHT := 1.6
const GRAPPLE_STRIKES := [&"g_punch", &"g_elbow", &"g_body", &"g_up_punch", &"short_punch", &"c_elbow"]

## Off by default: synthesized grunts are the least convincing sound (listen to
## build/audio/grunt_*.wav). The striker's exhale is on.
var grunts_enabled := false
var exhale_enabled := true

var bank: AudioBank
## Sounds started since setup()/reset() (tests, debugging) and the last one started.
var play_count := 0
var last_sound: StringName = &""

var _pool: Array[AudioStreamPlayer3D] = []
var _started: PackedInt64Array = PackedInt64Array()
var _tick := 0
var _bed_calm: AudioStreamPlayer
var _bed_hype: AudioStreamPlayer
var _crowd_fx: Array[AudioStreamPlayer] = []
var _crowd_rr := 0
var _bell: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()
var _seed := 0
var _last_variant: Dictionary = {}
var _hype := 0.0
var _hype_smooth := 0.0
var _roar_level := 0.0  # decays; a new roar must beat it
var _ooh_cooldown := 0.0
var _task := -1
var _ready_done := false
var _pending_bell := 0
var _swing_voice := PackedInt32Array([-1, -1])
var _swing_tick := PackedInt64Array([0, 0])
## Swooshes stopped because their strike connected (tests, debugging).
var swings_cut := 0


## Builds the sounds, buses and players. async = true synthesizes on a
## WorkerThreadPool group task (all cores) so the game starts at once; until then every call is a silent
## no-op, except bell(), which is remembered and rung when the sounds are ready.
func setup(rng_seed := 0, async := false) -> void:
	_seed = rng_seed
	ensure_buses()
	if bank == null:
		bank = AudioBank.new()
		if async:
			_task = bank.start_build()
			return
		bank.build()
	if _task == -1 and not _ready_done:
		_finish_setup()
	elif _ready_done:
		reset(rng_seed)


func is_ready() -> bool:
	return _ready_done


func _finish_setup() -> void:
	for sound: StringName in AudioBank.SPECS:
		_last_variant[sound] = -1
	if _pool.is_empty():
		_create_players()
	_ready_done = true
	reset(_seed)
	if _pending_bell > 0:
		bell(_pending_bell)
		_pending_bell = 0


## Blocks until an async setup() has finished (tests, tools). No-op when not building.
func wait_until_ready() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1
		if bank.finish_build():
			_finish_setup()


## Stops a running async build: jobs not started yet return at once, so this only waits
## for the ones in progress (well under a second). The sounds stay unbuilt; call setup()
## again to rebuild. Runs automatically when the node leaves the tree or is freed.
func cancel_build() -> void:
	if _task >= 0:
		bank.cancelled = true
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1
		bank = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_PREDELETE:
		cancel_build()


## Stops every one-shot, re-seeds the variation RNG and keeps (or starts) the crowd bed.
func reset(rng_seed := -1) -> void:
	if rng_seed >= 0:
		_seed = rng_seed
	_rng.seed = _seed + 0x5eed
	for sound: StringName in _last_variant:
		_last_variant[sound] = -1
	for p in _pool:
		p.stop()
	for p in _crowd_fx:
		p.stop()
	if _bell != null:
		_bell.stop()
	_started.fill(0)
	_swing_voice.fill(-1)
	swings_cut = 0
	_tick = 0
	play_count = 0
	last_sound = &""
	_hype = 0.0
	_roar_level = 0.0
	_ooh_cooldown = 0.0
	_apply_bed_volumes()
	if is_inside_tree() and _bed_calm != null and not _bed_calm.playing:
		_bed_calm.play(_rng.randf() * 7.0)
		_bed_hype.play(_rng.randf() * 7.0)


func set_crowd_hype(h: float) -> void:
	_hype = clampf(h, 0.0, 1.0)


## count 1 = round start, 2+ = the "ding ding ding" at the end.
func bell(count := 1) -> void:
	if _bell == null:
		_pending_bell = count
		return
	_bell.stream = bank.get_stream(&"bell_triple" if count >= 2 else &"bell_single", 0)
	_bell.volume_db = AudioBank.db_of(&"bell_single")
	_count(&"bell_triple" if count >= 2 else &"bell_single")
	if is_inside_tree():
		_bell.play()


## A strike that missed. kick: the heavier whoosh; near_miss: the crowd may "ooh".
func whoosh(pos: Vector3, kick := false, near_miss := false) -> void:
	play_at(&"whoosh_kick" if kick else &"whoosh_punch", pos + Vector3(0.0, 0.3 if kick else 1.3, 0.0), 0.0, 0.08)
	if near_miss and _ooh_cooldown <= 0.0:
		crowd_shot(&"crowd_ooh", -4.0)
		_ooh_cooldown = 5.0


## Strike swoosh as the active phase starts (WhiffTracker). attacker 0 / 1, pos = the
## striking limb. A later hit / blocked event of that attacker stops it again.
func swing(attacker: int, pos: Vector3, kick: bool) -> void:
	var idx := play_at(&"whoosh_kick" if kick else &"whoosh_punch", pos, 0.0, 0.08)
	if attacker >= 0 and attacker < 2:
		_swing_voice[attacker] = idx
		_swing_tick[attacker] = _tick


## The strike just missed by a hair: the crowd "ooh" (5 s cooldown).
func near_miss() -> void:
	if _ooh_cooldown <= 0.0:
		crowd_shot(&"crowd_ooh", -4.0)
		_ooh_cooldown = 5.0


## Stops the attacker's swoosh (if that voice was not reused since), so it never plays
## over the impact.
func _cut_swing(attacker: int) -> void:
	if attacker < 0 or attacker >= 2:
		return
	var idx := _swing_voice[attacker]
	if idx >= 0 and _started[idx] == _swing_tick[attacker]:
		_pool[idx].stop()
		swings_cut += 1
	_swing_voice[attacker] = -1


## The sound an event starts with (&"" = none). Pure mapping, used by on_combat_event.
func primary_sound(e: CombatEvent) -> StringName:
	match e.type:
		&"hit":
			return impact_for(e.strike, e.zone, e.damage, e.counter)
		&"blocked":
			if e.strike == &"knee" or GRAPPLE_STRIKES.has(e.strike):
				return &"gnp_thud"
			return &"block_kick" if _is_kick(e.strike) else &"block_glove"
		&"rocked", &"tko", &"submission":
			return &"crowd_roar"
		&"body_hurt", &"choke_escape":
			return &"crowd_ooh"
		&"knockdown", &"ko":
			return &"body_fall"
		&"takedown":
			return &"slam"
		&"cage":
			return &"body_fall"
		&"sweep":
			return &"body_fall"
		&"clinch", &"clinch_break", &"sprawl", &"neck", &"stuffed", &"position", &"standup", &"choke", &"held", &"turn":
			return &"scramble"
		&"denied":
			return &"block_glove"
	return &""


static func impact_for(strike: StringName, zone: StringName, damage: float, counter: bool) -> StringName:
	if strike == &"knee":
		return &"knee"
	if GRAPPLE_STRIKES.has(strike):
		return &"gnp_thud"
	if _is_kick(strike):
		match zone:
			&"legs":
				return &"kick_leg"
			&"body":
				return &"kick_body"
		return &"kick_head"
	if zone == &"body":
		return &"punch_body"
	return &"punch_head_heavy" if damage >= 8.0 or counter else &"punch_head"


static func _is_kick(strike: StringName) -> bool:
	if FollowUpData.MOVES.has(strike):
		return FollowUpData.MOVES[strike].kind == &"kick"
	return StrikeData.STRIKES.has(strike) and StrikeData.STRIKES[strike].kind == &"kick"


## positions: [fighter a, fighter b] floor positions (optional; e.position is the fallback).
func on_combat_event(e: CombatEvent, positions: PackedVector3Array = PackedVector3Array()) -> void:
	var sound := primary_sound(e)
	if sound == &"":
		return
	if e.type == &"hit" or e.type == &"blocked":
		_cut_swing(e.attacker)  # the impact replaces the swoosh
	var dfd_pos := _fighter_pos(1 - e.attacker, positions, e.position)
	var mid := _mid(positions, e.position)
	var strength := clampf(e.damage / 15.0, 0.0, 1.0)
	match e.type:
		&"hit":
			play_at(sound, e.position, lerpf(-6.0, 1.5, strength), 0.06)
			_exhale(e.attacker, positions, e.position)
			if grunts_enabled and e.damage >= 10.0:
				play_at(&"grunt", dfd_pos + Vector3(0.0, HEAD_HEIGHT, 0.0), 0.0, 0.05)
			if e.damage >= 12.0 or (e.counter and e.damage >= 9.0):
				roar(0.55 + 0.3 * strength)
		&"blocked":
			play_at(sound, e.position, lerpf(-4.0, 0.0, clampf(e.stamina_damage / 8.0, 0.0, 1.0)), 0.06)
			_exhale(e.attacker, positions, e.position)
		&"rocked":
			roar(0.8)
		&"body_hurt":
			crowd_shot(&"crowd_ooh", -2.0)
			_ooh_cooldown = 3.0
			if grunts_enabled:
				play_at(&"grunt", dfd_pos + Vector3(0.0, 1.2, 0.0), 2.0, 0.05)
		&"knockdown":
			play_at(&"body_fall", dfd_pos, 0.0, 0.04)
			roar(1.0)
		&"ko":
			play_at(&"body_fall", dfd_pos, 1.5, 0.03)
			roar(1.0)
		&"tko":
			roar(1.0)
		&"submission":
			play_at(&"scramble", mid, 0.0, 0.08)
			roar(1.0)
		&"takedown":
			play_at(&"slam", dfd_pos, 0.0, 0.05)
			roar(0.6)
		&"sweep":
			play_at(&"scramble", mid, 0.0, 0.08)
			play_at(&"body_fall", mid, -5.0, 0.06)
			roar(0.45)
		&"choke":
			play_at(&"scramble", mid, 0.0, 0.08)
			roar(0.5)
		&"choke_escape":
			play_at(&"scramble", mid, 0.0, 0.08)
			crowd_shot(&"crowd_ooh", -3.0)
		&"denied":
			# The hands catch him; a timed block lands harder.
			play_at(sound, mid, 1.5 if e.counter else -3.0, 0.05)
			play_at(&"scramble", mid, -6.0, 0.08)
		&"held":
			play_at(sound, mid, -7.0, 0.08)
		&"sprawl", &"stuffed":
			play_at(&"scramble", mid, 2.0, 0.08)
			play_at(&"gnp_thud", mid, -8.0, 0.06)
		_:
			play_at(&"scramble", mid, -2.0, 0.08)


## Crowd roar; intensity 0..1. A roar only starts if it beats the one still ringing.
func roar(intensity: float) -> void:
	if intensity <= _roar_level + 0.15:
		return
	_roar_level = intensity
	crowd_shot(&"crowd_roar", lerpf(-10.0, 0.0, intensity))


func crowd_shot(sound: StringName, gain_db: float) -> void:
	if _crowd_fx.is_empty():
		return
	var p := _crowd_fx[_crowd_rr]
	_crowd_rr = (_crowd_rr + 1) % _crowd_fx.size()
	p.stream = bank.get_stream(sound, _pick_variant(sound))
	p.volume_db = AudioBank.db_of(sound) + gain_db + _rng.randf_range(-1.0, 1.0)
	p.pitch_scale = 1.0 + _rng.randf_range(-0.04, 0.04)
	_count(sound)
	if is_inside_tree():
		p.play()


## Plays `sound` at a world position on the 3D pool with random pitch (+-pitch_var) and level.
## Returns the pool voice used (-1 = not ready).
func play_at(sound: StringName, pos: Vector3, gain_db := 0.0, pitch_var := 0.05) -> int:
	if _pool.is_empty():
		return -1
	var idx := _free_voice()
	var p := _pool[idx]
	p.stop()
	p.stream = bank.get_stream(sound, _pick_variant(sound))
	p.position = pos
	p.volume_db = AudioBank.db_of(sound) + gain_db + _rng.randf_range(-1.5, 1.5)
	p.pitch_scale = 1.0 + _rng.randf_range(-pitch_var, pitch_var)
	_tick += 1
	_started[idx] = _tick
	_count(sound)
	if is_inside_tree():
		p.play()
	return idx


func pool_size() -> int:
	return _pool.size()


func _count(sound: StringName) -> void:
	play_count += 1
	last_sound = sound


func _exhale(attacker: int, positions: PackedVector3Array, fallback: Vector3) -> void:
	if exhale_enabled and attacker >= 0:
		play_at(&"exhale", _fighter_pos(attacker, positions, fallback) + Vector3(0.0, HEAD_HEIGHT, 0.0), 0.0, 0.08)


func _process(delta: float) -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_group_task_completed(_task):
			return
		WorkerThreadPool.wait_for_group_task_completion(_task)
		_task = -1
		if bank.finish_build():
			_finish_setup()
	_hype_smooth = move_toward(_hype_smooth, _hype, delta * (0.8 if _hype > _hype_smooth else 0.25))
	_roar_level = maxf(0.0, _roar_level - delta * 0.35)
	_ooh_cooldown -= delta
	_apply_bed_volumes()


func _apply_bed_volumes() -> void:
	if _bed_calm == null:
		return
	var h := _hype_smooth
	_bed_calm.volume_db = AudioBank.db_of(&"crowd_calm") + linear_to_db(lerpf(1.0, 0.55, h))
	_bed_hype.volume_db = AudioBank.db_of(&"crowd_hype") + linear_to_db(maxf(0.001, pow(h, 1.3)))
	_bed_hype.pitch_scale = 1.0 + 0.03 * h


## A voice that is not playing (round robin), otherwise the oldest one.
func _free_voice() -> int:
	var oldest := 0
	for k in POOL_SIZE:
		var i := (_tick + k) % POOL_SIZE
		if not _pool[i].playing:
			return i
		if _started[i] < _started[oldest]:
			oldest = i
	return oldest


## A random variant, never the same one twice in a row.
func _pick_variant(sound: StringName) -> int:
	var n := bank.variant_count(sound)
	if n <= 1:
		return 0
	var last: int = _last_variant.get(sound, -1)
	var v := _rng.randi_range(0, n - 1)
	if v == last:
		v = (v + 1 + _rng.randi_range(0, n - 2)) % n
	_last_variant[sound] = v
	return v


func _fighter_pos(i: int, positions: PackedVector3Array, fallback: Vector3) -> Vector3:
	if i >= 0 and i < positions.size():
		return positions[i]
	return Vector3(fallback.x, 0.0, fallback.z)


func _mid(positions: PackedVector3Array, fallback: Vector3) -> Vector3:
	if positions.size() >= 2:
		return (positions[0] + positions[1]) * 0.5 + Vector3(0.0, 0.5, 0.0)
	return fallback


func _create_players() -> void:
	_started.resize(POOL_SIZE)
	for i in POOL_SIZE:
		var p := AudioStreamPlayer3D.new()
		p.name = "Sfx%d" % i
		p.bus = SFX_BUS
		p.unit_size = 6.0
		p.max_distance = 60.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.attenuation_filter_cutoff_hz = 14000.0
		p.attenuation_filter_db = -6.0
		p.panning_strength = 0.7
		p.max_polyphony = 1
		add_child(p)
		_pool.append(p)
	_bed_calm = _player2d("CrowdCalm", CROWD_BUS, bank.get_stream(&"crowd_calm", 0))
	_bed_hype = _player2d("CrowdHype", CROWD_BUS, bank.get_stream(&"crowd_hype", 0))
	for i in CROWD_ONESHOTS:
		_crowd_fx.append(_player2d("CrowdFx%d" % i, CROWD_BUS, null))
	_bell = _player2d("Bell", SFX_BUS, null)


func _player2d(n: String, bus: StringName, stream: AudioStream) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.name = n
	p.bus = bus
	p.stream = stream
	add_child(p)
	return p


## Creates SFX and Crowd (sending to Master) and the Master dynamics once; safe to call again.
static func ensure_buses() -> void:
	var master := AudioServer.get_bus_index(&"Master")
	if not _has_effect(master, "AudioEffectCompressor"):
		var comp := AudioEffectCompressor.new()
		comp.threshold = -14.0
		comp.ratio = 3.0
		comp.attack_us = 3000.0
		comp.release_ms = 200.0
		comp.gain = 2.0
		AudioServer.add_bus_effect(master, comp)
	if not _has_effect(master, "AudioEffectHardLimiter"):
		var lim := AudioEffectHardLimiter.new()
		lim.ceiling_db = -0.5
		lim.release = 0.1
		AudioServer.add_bus_effect(master, lim)
	if AudioServer.get_bus_index(SFX_BUS) < 0:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, SFX_BUS)
		AudioServer.set_bus_send(i, &"Master")
		var rev := AudioEffectReverb.new()  # big hall, mostly dry: the arena
		rev.room_size = 0.7
		rev.damping = 0.55
		rev.spread = 1.0
		rev.predelay_msec = 35.0
		rev.hipass = 0.25
		rev.dry = 1.0
		rev.wet = 0.12
		AudioServer.add_bus_effect(i, rev)
	if AudioServer.get_bus_index(CROWD_BUS) < 0:
		var i := AudioServer.bus_count
		AudioServer.add_bus(i)
		AudioServer.set_bus_name(i, CROWD_BUS)
		AudioServer.set_bus_send(i, &"Master")
		AudioServer.set_bus_volume_db(i, -2.0)


static func _has_effect(bus: int, cls: String) -> bool:
	for k in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, k).get_class() == cls:
			return true
	return false
