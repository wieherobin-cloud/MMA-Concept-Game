class_name AudioBank
extends RefCounted
## Procedurally synthesized fight sounds (no sample files). build() renders every variant of
## every sound in SPECS once, deterministically (seeded per sound and variant), and keeps the
## AudioStreamWAVs. render(name, v) returns the float buffer itself (tests, render_audio.gd).
##
## Impacts are layered like foley: a pitched low "thump" (sine with a falling pitch), a
## band-passed noise "slap" (skin / leather), a mid "flesh" band, a 2-3 ms high transient
## and an optional second slap a few ms later (two contact points: shin then foot, two gloves).

const SFX_RATE := 32000
const CROWD_RATE := 22050

## len (s), rate, variants, loop, stereo (bed only), db = playback level relative to 0 dB peak.
const SPECS := {
	&"punch_head": {len = 0.30, rate = SFX_RATE, variants = 4, db = -3.0},
	&"punch_head_heavy": {len = 0.45, rate = SFX_RATE, variants = 4, db = 0.0},
	&"punch_body": {len = 0.45, rate = SFX_RATE, variants = 4, db = -2.0},
	&"kick_leg": {len = 0.50, rate = SFX_RATE, variants = 4, db = -1.0},
	&"kick_body": {len = 0.60, rate = SFX_RATE, variants = 4, db = 0.0},
	&"kick_head": {len = 0.60, rate = SFX_RATE, variants = 3, db = 0.0},
	&"block_glove": {len = 0.30, rate = SFX_RATE, variants = 4, db = -5.0},
	&"block_kick": {len = 0.45, rate = SFX_RATE, variants = 3, db = -3.0},
	&"gnp_thud": {len = 0.50, rate = SFX_RATE, variants = 4, db = -2.0},
	&"knee": {len = 0.50, rate = SFX_RATE, variants = 3, db = -1.0},
	&"whoosh_punch": {len = 0.25, rate = SFX_RATE, variants = 4, db = -12.0},
	&"whoosh_kick": {len = 0.40, rate = SFX_RATE, variants = 3, db = -10.0},
	&"body_fall": {len = 1.00, rate = SFX_RATE, variants = 3, db = 0.0},
	&"slam": {len = 1.20, rate = SFX_RATE, variants = 3, db = 0.0},
	&"scramble": {len = 0.70, rate = SFX_RATE, variants = 4, db = -9.0},
	&"exhale": {len = 0.16, rate = SFX_RATE, variants = 4, db = -20.0},
	&"grunt": {len = 0.28, rate = SFX_RATE, variants = 3, db = -14.0},
	&"bell_single": {len = 4.5, rate = SFX_RATE, variants = 1, db = -4.0},
	&"bell_triple": {len = 5.0, rate = SFX_RATE, variants = 1, db = -4.0},
	&"crowd_calm": {len = 8.0, rate = CROWD_RATE, variants = 1, loop = true, stereo = true, db = -10.0},
	&"crowd_hype": {len = 8.0, rate = CROWD_RATE, variants = 1, loop = true, stereo = true, db = -8.0},
	&"crowd_roar": {len = 3.6, rate = CROWD_RATE, variants = 2, db = -3.0},
	&"crowd_ooh": {len = 1.8, rate = CROWD_RATE, variants = 2, db = -5.0},
}

const LOOP_XFADE := 0.5

## name -> Array[AudioStreamWAV]
var streams: Dictionary = {}
var build_ms := 0.0
var seed_base := 0


func _init(base_seed := 0) -> void:
	seed_base = base_seed


static func names() -> Array:
	return SPECS.keys()


static func frames_of(sound: StringName) -> int:
	var s: Dictionary = SPECS[sound]
	return int(roundf(float(s.len) * float(s.rate)))


## Crowd sounds are the slowest jobs and the crowd bed is heard first: they go first.
const BUILD_FIRST := [&"crowd_hype", &"crowd_roar", &"crowd_calm", &"crowd_ooh", &"bell_triple", &"bell_single"]

## Set from any thread to stop a running build; jobs not started yet return at once.
var cancelled := false

var _jobs: Array = []  # [sound, variant]
var _results: Array = []  # AudioStreamWAV per job
var _mutex := Mutex.new()
var _build_t0 := 0


## Synchronous build on all cores (one WorkerThreadPool job per sound variant).
func build() -> void:
	var task := start_build()
	WorkerThreadPool.wait_for_group_task_completion(task)
	finish_build()


## Starts the build as a WorkerThreadPool group task and returns its id. When the task is
## completed, call finish_build() on the main thread. Each variant has its own seed, so
## the job order does not change any sound.
func start_build() -> int:
	_build_t0 = Time.get_ticks_usec()
	cancelled = false
	_jobs.clear()
	var order: Array = BUILD_FIRST.duplicate()
	for sound: StringName in SPECS:
		if not order.has(sound):
			order.append(sound)
	for sound: StringName in order:
		for v in int((SPECS[sound] as Dictionary).variants):
			_jobs.append([sound, v])
	_results.clear()
	_results.resize(_jobs.size())
	return WorkerThreadPool.add_group_task(_build_job, _jobs.size(), -1, false, "AudioBank synthesis")


func _build_job(i: int) -> void:
	if cancelled:
		return
	var sound: StringName = _jobs[i][0]
	var v: int = _jobs[i][1]
	var s: Dictionary = SPECS[sound]
	var buf := render(sound, v)
	if cancelled:
		return
	var shift := (buf.size() / 2) if s.get("stereo", false) else 0
	var w := AudioSynth.to_wav(buf, int(s.rate), s.get("loop", false), shift)
	_mutex.lock()
	_results[i] = w
	_mutex.unlock()


## Collects the finished jobs into `streams`. Returns false if the build was cancelled.
func finish_build() -> bool:
	if cancelled:
		return false
	streams.clear()
	for sound: StringName in SPECS:
		var list: Array[AudioStreamWAV] = []
		list.resize(int((SPECS[sound] as Dictionary).variants))
		streams[sound] = list
	for i in _jobs.size():
		var list: Array[AudioStreamWAV] = streams[_jobs[i][0]]
		list[_jobs[i][1]] = _results[i]
	_results.clear()
	build_ms = (Time.get_ticks_usec() - _build_t0) / 1000.0
	return true


func has(sound: StringName) -> bool:
	return streams.has(sound)


func variant_count(sound: StringName) -> int:
	return (streams[sound] as Array).size() if streams.has(sound) else 0


func get_stream(sound: StringName, v: int) -> AudioStreamWAV:
	var list: Array = streams[sound]
	return list[posmod(v, list.size())]


static func db_of(sound: StringName) -> float:
	return float((SPECS[sound] as Dictionary).get("db", 0.0))


## Renders one variant as a mono float buffer of exactly frames_of(sound) samples, peak <= 1.
func render(sound: StringName, v: int) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(sound)) + v * 1000003 + seed_base * 7919
	var s: Dictionary = SPECS[sound]
	var sr := float(s.rate)
	var n := frames_of(sound)
	var b: PackedFloat32Array
	match sound:
		&"punch_head":
			b = _impact(n, sr, rng, {thump = [150.0, 75.0, 0.02, 0.045, 0.7], slap = [2000.0, 0.9, 0.016, 1.0],
				flesh = [500.0, 1.0, 0.03, 0.55], click = [1.0, 0.002], drive = 1.8})
		&"punch_head_heavy":
			b = _impact(n, sr, rng, {thump = [120.0, 58.0, 0.025, 0.07, 1.0], slap = [1700.0, 0.8, 0.024, 1.0],
				flesh = [420.0, 1.0, 0.045, 0.7], click = [1.0, 0.0025], tail = [300.0, 0.08, 0.25], drive = 2.4})
		&"punch_body":
			b = _impact(n, sr, rng, {thump = [95.0, 48.0, 0.03, 0.085, 1.0], slap = [1100.0, 0.8, 0.022, 0.55],
				flesh = [300.0, 0.9, 0.06, 0.8], click = [0.35, 0.002], tail = [200.0, 0.1, 0.3], drive = 1.6})
		&"kick_leg":
			b = _impact(n, sr, rng, {thump = [85.0, 45.0, 0.03, 0.075, 0.75], slap = [1300.0, 0.7, 0.038, 1.0],
				flesh = [450.0, 1.0, 0.05, 0.6], click = [1.0, 0.003], second = [0.006, 0.45], drive = 2.0})
		&"kick_body":
			b = _impact(n, sr, rng, {thump = [75.0, 40.0, 0.035, 0.11, 1.0], slap = [1000.0, 0.7, 0.032, 0.85],
				flesh = [260.0, 0.9, 0.08, 0.8], click = [0.7, 0.003], second = [0.005, 0.3],
				tail = [180.0, 0.14, 0.35], drive = 2.2})
		&"kick_head":
			b = _impact(n, sr, rng, {thump = [115.0, 55.0, 0.025, 0.08, 0.9], slap = [1600.0, 0.8, 0.03, 1.0],
				flesh = [450.0, 1.0, 0.05, 0.6], click = [1.0, 0.003], second = [0.004, 0.35],
				tail = [300.0, 0.1, 0.3], drive = 2.6})
		&"block_glove":
			b = _impact(n, sr, rng, {thump = [170.0, 110.0, 0.015, 0.03, 0.45], slap = [800.0, 2.2, 0.022, 1.0],
				flesh = [1900.0, 1.6, 0.01, 0.45], click = [0.5, 0.0015], second = [0.005, 0.35],
				ring = [[260.0, 0.03, 0.3], [410.0, 0.02, 0.18]], drive = 1.4})
		&"block_kick":
			b = _impact(n, sr, rng, {thump = [110.0, 65.0, 0.02, 0.055, 0.8], slap = [950.0, 1.6, 0.03, 1.0],
				flesh = [2000.0, 1.4, 0.012, 0.4], click = [0.7, 0.0025], second = [0.007, 0.4],
				ring = [[220.0, 0.04, 0.25]], drive = 1.8})
		&"gnp_thud":
			b = _impact(n, sr, rng, {thump = [90.0, 45.0, 0.03, 0.08, 1.0], slap = [1200.0, 0.8, 0.02, 0.5],
				flesh = [320.0, 0.9, 0.05, 0.7], click = [0.4, 0.002], tail = [160.0, 0.12, 0.45], drive = 2.0})
		&"knee":
			b = _impact(n, sr, rng, {thump = [80.0, 42.0, 0.03, 0.1, 1.0], slap = [900.0, 0.8, 0.025, 0.6],
				flesh = [280.0, 0.9, 0.07, 0.8], click = [0.5, 0.002], tail = [200.0, 0.1, 0.3], drive = 2.2})
		&"whoosh_punch":
			b = _whoosh(n, sr, rng, 350.0, 1300.0, 1.4)
		&"whoosh_kick":
			b = _whoosh(n, sr, rng, 220.0, 900.0, 1.1)
		&"body_fall":
			b = _fall(n, sr, rng, false)
		&"slam":
			b = _fall(n, sr, rng, true)
		&"scramble":
			b = _scramble(n, sr, rng)
		&"exhale":
			b = _exhale(n, sr, rng)
		&"grunt":
			b = _grunt(n, sr, rng)
		&"bell_single":
			b = _bell(n, sr, rng, PackedFloat32Array([0.0]))
		&"bell_triple":
			b = _bell(n, sr, rng, PackedFloat32Array([0.0, 0.3, 0.6]))
		&"crowd_calm":
			b = _crowd_bed(n, sr, rng, false)
		&"crowd_hype":
			b = _crowd_bed(n, sr, rng, true)
		&"crowd_roar":
			b = _roar(n, sr, rng)
		&"crowd_ooh":
			b = _ooh(n, sr, rng)
		_:
			b = AudioSynth.zeros(n)
	if b.size() != n:
		b.resize(n)
	if not s.get("loop", false):
		AudioSynth.fade_out(b, 0.01, sr)
	return AudioSynth.normalize(b, 0.95)


# ---------------------------------------------------------------------------------------
# Generators

## +-amount random factor.
static func _vary(rng: RandomNumberGenerator, x: float, amount := 0.08) -> float:
	return x * (1.0 + rng.randf_range(-amount, amount))


## Layered impact. p: thump [f0, f1, glide, tau, amp], slap/flesh [fc, q, tau, amp],
## click [amp, len], second [delay, amp] (repeat of the slap), tail [lp fc, tau, amp],
## ring [[f, tau, amp], ...] (damped sines: hollow glove / forearm), drive.
static func _impact(n: int, sr: float, rng: RandomNumberGenerator, p: Dictionary) -> PackedFloat32Array:
	var out := AudioSynth.zeros(n)
	var th: Array = p.thump
	var f0 := _vary(rng, th[0])
	AudioSynth.add_into(out, AudioSynth.thump(n, f0, _vary(rng, th[1]), th[2], _vary(rng, th[3]), sr), 0, th[4])
	var sl: Array = p.slap
	var sl_fc := _vary(rng, sl[0], 0.12)
	var sl_tau := _vary(rng, sl[2])
	var slap := AudioSynth.burst(mini(n, int(sl_tau * 8.0 * sr)), rng, AudioSynth.BP, sl_fc, sl[1], 0.0004, sl_tau, sr)
	AudioSynth.filter(slap, AudioSynth.HP, 250.0, 0.7, sr)
	AudioSynth.add_into(out, AudioSynth.normalize(slap, 1.0), 0, sl[3])
	if p.has("second"):
		var se: Array = p.second
		var slap2 := AudioSynth.burst(slap.size(), rng, AudioSynth.BP, sl_fc * 1.15, sl[1], 0.0004, sl_tau * 0.8, sr)
		AudioSynth.add_into(out, AudioSynth.normalize(slap2, 1.0), int(_vary(rng, se[0], 0.25) * sr), se[1])
	var fl: Array = p.flesh
	var fl_tau := _vary(rng, fl[2])
	var flesh := AudioSynth.burst(mini(n, int(fl_tau * 8.0 * sr)), rng, AudioSynth.BP, _vary(rng, fl[0], 0.12), fl[1], 0.001, fl_tau, sr)
	AudioSynth.add_into(out, AudioSynth.normalize(flesh, 1.0), 0, fl[3])
	var cl: Array = p.click
	var ncl := maxi(8, int(float(cl[1]) * sr))
	var click := AudioSynth.white(ncl, rng)
	AudioSynth.filter(click, AudioSynth.HP, 2800.0, 0.7, sr)
	for i in ncl:
		var t := 1.0 - float(i) / ncl
		click[i] *= t * t
	AudioSynth.add_into(out, AudioSynth.normalize(click, 1.0), 0, float(cl[0]) * 0.6)
	if p.has("tail"):
		var ta: Array = p.tail
		var tail := AudioSynth.burst(n, rng, AudioSynth.LP, ta[0], 0.7, 0.004, _vary(rng, ta[1]), sr)
		AudioSynth.add_into(out, AudioSynth.normalize(tail, 1.0), 0, float(ta[2]) * 0.6)
	if p.has("ring"):
		for r: Array in p.ring:
			AudioSynth.add_into(out, AudioSynth.thump(n, _vary(rng, r[0], 0.05), _vary(rng, r[0], 0.05) * 0.97, 0.05, r[1], sr), 0, r[2])
	AudioSynth.drive(out, _vary(rng, p.get("drive", 1.0), 0.1))
	AudioSynth.filter(out, AudioSynth.HP, 32.0, 0.7, sr)  # no sub-sonic DC from the drive
	return out


## Air rush: noise through a band-pass whose centre rises and falls with the swing speed.
static func _whoosh(n: int, sr: float, rng: RandomNumberGenerator, f_lo: float, f_span: float, q: float) -> PackedFloat32Array:
	var b := AudioSynth.pink(n, rng)
	var block := 64
	var blocks := n / block + 1
	var fcs := PackedFloat32Array()
	fcs.resize(blocks)
	var skew := rng.randf_range(0.55, 0.8)  # fast start, longer tail
	var span := _vary(rng, f_span, 0.15)
	var env := PackedFloat32Array()
	env.resize(n)
	for i in n:
		var t := float(i) / n
		var e := sin(PI * pow(t, skew))
		env[i] = e * e
	for k in blocks:
		fcs[k] = f_lo + span * env[mini(k * block, n - 1)]
	AudioSynth.sweep_bp(b, fcs, block, q, sr)
	var low := AudioSynth.filter(AudioSynth.pink(n, rng), AudioSynth.LP, 280.0, 0.7, sr)
	for i in n:
		b[i] = (b[i] * 2.0 + low[i] * 0.8) * pow(env[i], 1.3)
	return b


## A body hitting the canvas: main impact, a few limb / head impacts, the stage resonance.
## slam = takedown: an air rush, then a heavier impact (two bodies).
static func _fall(n: int, sr: float, rng: RandomNumberGenerator, slam: bool) -> PackedFloat32Array:
	var out := AudioSynth.zeros(n)
	var at := 0
	if slam:
		var rush := AudioSynth.pink(int(0.12 * sr), rng)
		AudioSynth.filter(rush, AudioSynth.LP, 500.0, 0.7, sr)
		for i in rush.size():
			var t := float(i) / rush.size()
			rush[i] *= t * t * 0.5
		AudioSynth.add_into(out, rush, 0, 1.0)
		at = rush.size()
	var main_n := n - at
	var main := _impact(main_n, sr, rng, {
		thump = [55.0 if slam else 65.0, 28.0 if slam else 32.0, 0.04, 0.22 if slam else 0.16, 1.0],
		slap = [900.0, 0.6, 0.05, 0.8], flesh = [250.0, 0.8, 0.09, 0.7], click = [0.5, 0.003],
		tail = [120.0, 0.28 if slam else 0.22, 0.55], drive = 2.2})
	AudioSynth.add_into(out, main, at, 1.0)
	var limbs := 3 if slam else 2
	for l in limbs:
		var delay := at + int(rng.randf_range(0.06, 0.33) * sr)
		var ln := int(0.25 * sr)
		var limb := _impact(ln, sr, rng, {thump = [110.0, 70.0, 0.02, 0.04, 0.7], slap = [1400.0, 0.8, 0.02, 0.8],
			flesh = [400.0, 1.0, 0.03, 0.5], click = [0.3, 0.002], drive = 1.5})
		AudioSynth.add_into(out, limb, delay, rng.randf_range(0.2, 0.4))
	return out


## Grappling: cloth / skin rustle grains and a light body bump.
static func _scramble(n: int, sr: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var hi := AudioSynth.white(n, rng)
	AudioSynth.filter(hi, AudioSynth.BP, 2300.0, 0.7, sr)
	var mid := AudioSynth.pink(n, rng)
	AudioSynth.filter(mid, AudioSynth.BP, 650.0, 0.8, sr)
	var amp := AudioSynth.zeros(n)
	var grains := rng.randi_range(6, 9)
	for g in grains:
		var start := int(rng.randf_range(0.0, 0.5) * sr)
		var glen := int(rng.randf_range(0.025, 0.09) * sr)
		var a := rng.randf_range(0.3, 1.0)
		for i in glen:
			if start + i >= n:
				break
			amp[start + i] += a * (0.5 - 0.5 * cos(TAU * float(i) / glen))
	var out := AudioSynth.zeros(n)
	for i in n:
		out[i] = (hi[i] * 1.2 + mid[i] * 1.6) * amp[i]
	for k in 2:
		var bump := AudioSynth.thump(int(0.2 * sr), _vary(rng, 120.0), 80.0, 0.02, 0.035, sr)
		AudioSynth.add_into(out, bump, int(rng.randf_range(0.0, 0.4) * sr), 0.25)
	return out


## The sharp "tss" a fighter breathes out with each strike.
static func _exhale(n: int, sr: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := AudioSynth.white(n, rng)
	var sh := b.duplicate()
	AudioSynth.filter(b, AudioSynth.BP, _vary(rng, 4300.0, 0.12), 1.1, sr)
	AudioSynth.filter(sh, AudioSynth.BP, _vary(rng, 1900.0, 0.1), 2.0, sr)
	for i in n:
		b[i] += sh[i] * 0.35
	return AudioSynth.env_decay(b, 0.006, _vary(rng, 0.04), sr, 0.02)


## Short effort grunt: a falling glottal pulse train through "uh" formants plus breath.
static func _grunt(n: int, sr: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var contour := PackedFloat32Array()
	var blocks := n / 256 + 1
	contour.resize(blocks)
	for k in blocks:
		contour[k] = 1.0 - 0.22 * float(k) / blocks
	var voice := AudioSynth.choir(n, sr, rng, 1, 100.0, 125.0, contour, 0.0)
	var breath := AudioSynth.white(n, rng)
	for i in n:
		voice[i] += breath[i] * 0.25
	var f := [[_vary(rng, 640.0, 0.05), 6.0, 1.0], [_vary(rng, 1190.0, 0.05), 7.0, 0.5], [2390.0, 8.0, 0.22]]
	var out := AudioSynth.formant(voice, f, sr)
	AudioSynth.filter(out, AudioSynth.HP, 90.0, 0.7, sr)
	return AudioSynth.env_decay(out, 0.015, _vary(rng, 0.07), sr, 0.06)


## Ring bell: inharmonic partials (ratios of a struck bowl bell), the high ones decaying
## faster, slight beating pairs, and a short metallic strike transient.
static func _bell(n: int, sr: float, rng: RandomNumberGenerator, strikes: PackedFloat32Array) -> PackedFloat32Array:
	const PARTIALS := [  # ratio, amp, decay tau (s)
		[1.0, 1.0, 1.3], [1.004, 0.45, 1.2], [2.08, 0.55, 1.0], [2.71, 0.65, 0.8], [3.39, 0.35, 0.6],
		[4.17, 0.42, 0.45], [5.10, 0.25, 0.32], [6.28, 0.18, 0.22], [7.55, 0.12, 0.16], [9.10, 0.08, 0.11]]
	var f0 := 820.0
	# One strike, rendered once (damped complex rotation per partial: no sin() per sample).
	var one := AudioSynth.zeros(n)
	for p: Array in PARTIALS:
		var w := TAU * f0 * float(p[0]) / sr
		var k := exp(-1.0 / (float(p[2]) * sr))
		var cr := cos(w) * k
		var ci := sin(w) * k
		var ph := rng.randf() * TAU
		var re := cos(ph) * float(p[1])
		var im := sin(ph) * float(p[1])
		for i in n:
			one[i] += im
			var nr := re * cr - im * ci
			im = re * ci + im * cr
			re = nr
			if absf(re) + absf(im) < 1e-5:
				break
	var hit := AudioSynth.burst(int(0.012 * sr), rng, AudioSynth.HP, 3500.0, 0.7, 0.0002, 0.003, sr)
	AudioSynth.add_into(one, hit, 0, 1.5)
	var out := AudioSynth.zeros(n)
	for st in strikes:
		AudioSynth.add_into(out, one, int(st * sr), rng.randf_range(0.85, 1.0))
	return AudioSynth.fade_out(out, 0.8, sr)


## Crowd bed (loops): pink noise through drifting vowel formants, each band with its own
## slow and syllable-rate modulation (many people talking), applause and, when hyped,
## a yelling chorus and whistles.
func _crowd_bed(n: int, sr: float, rng: RandomNumberGenerator, hype: bool) -> PackedFloat32Array:
	var x := int(LOOP_XFADE * sr)
	var m := n + x
	var src := AudioSynth.pink(m, rng)
	var f := [[650.0, 1.1, 1.0], [1250.0, 1.3, 0.75], [2600.0, 1.6, 0.4]] if hype \
		else [[420.0, 1.2, 1.0], [1000.0, 1.4, 0.6], [2400.0, 1.8, 0.25]]
	var out := AudioSynth.zeros(m)
	for band: Array in f:
		if cancelled:
			return AudioSynth.zeros(n)
		var b := AudioSynth.filter(src.duplicate(), AudioSynth.BP, band[0], band[1], sr)
		# Level curves at 1/32 of the rate: <= 5 Hz modulation, no audible steps.
		var mb := (m >> 5) + 1
		var fast := AudioSynth.smooth_random(mb, sr / 32.0, 5.0 if hype else 3.0, rng)
		var slow := AudioSynth.smooth_random(mb, sr / 32.0, 0.5 if hype else 0.25, rng)
		var depth := 0.4 if hype else 0.3
		var g: float = band[2]
		var gm := 0.0
		for i in m:
			if i & 31 == 0:
				var k := i >> 5
				gm = g * (1.0 + depth * fast[k]) * (1.0 + 0.25 * slow[k])
			out[i] += b[i] * gm
	var rumble := AudioSynth.filter(src.duplicate(), AudioSynth.LP, 200.0, 0.7, sr)
	AudioSynth.add_into(out, rumble, 0, 0.5)
	AudioSynth.add_into(out, AudioSynth.claps(m, sr, rng, 35.0 if hype else 3.0, 0.0, m / sr), 0, 0.5 if hype else 0.25)
	if hype and not cancelled:
		var contour := PackedFloat32Array([1.0])
		var yell := AudioSynth.choir(m, sr, rng, 8, 150.0, 330.0, contour, 0.0, 1.2)
		AudioSynth.filter(yell, AudioSynth.LP, 3500.0, 0.7, sr)
		var vowel := AudioSynth.formant(yell, [[760.0, 4.0, 1.0], [1150.0, 5.0, 0.6], [2500.0, 6.0, 0.25]], sr)
		AudioSynth.add_into(out, vowel, 0, 0.12)
		AudioSynth.add_into(out, AudioSynth.whistles(m, sr, rng, 4, 0.0, m / sr - 0.8), 0, 0.05)
	return AudioSynth.make_loop(out, x)


## Roar swell on a big moment: a rising "aah" chorus, bright noise, dense applause, whistles.
func _roar(n: int, sr: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var blocks := n / 256 + 1
	var contour := PackedFloat32Array()
	contour.resize(blocks)
	for k in blocks:
		var t := float(k * 256) / sr
		contour[k] = 1.0 + 0.18 * (1.0 - exp(-t / 0.25)) - 0.05 * t
	var voices := AudioSynth.choir(n, sr, rng, 12, 140.0, 330.0, contour, 0.3)
	AudioSynth.filter(voices, AudioSynth.LP, 3500.0, 0.7, sr)
	var out := AudioSynth.formant(voices, [[730.0, 3.5, 1.0], [1100.0, 4.5, 0.6], [2450.0, 5.5, 0.3]], sr)
	AudioSynth.normalize(out, 0.5)
	var noise := AudioSynth.pink(n, rng)
	var wash := AudioSynth.formant(noise, [[700.0, 1.0, 1.0], [1300.0, 1.2, 0.8], [2800.0, 1.5, 0.5]], sr)
	AudioSynth.normalize(wash, 0.5)
	AudioSynth.add_into(out, wash, 0, 1.0)
	var cl := AudioSynth.claps(n, sr, rng, 70.0, 0.25, n / sr)
	AudioSynth.normalize(cl, 0.35)
	AudioSynth.add_into(out, cl, 0, 1.0)
	AudioSynth.add_into(out, AudioSynth.whistles(n, sr, rng, 2, 0.4, 1.8), 0, 0.06)
	var peak_t := rng.randf_range(0.55, 0.8)
	for i in n:
		var t := float(i) / sr
		var e := 1.0 - exp(-t / 0.18)
		if t > peak_t:
			e *= exp(-(t - peak_t) / 1.0)
		out[i] *= e
	return out


## "Ooh" on a near miss: an "oo" chorus that rises a little, then falls away.
func _ooh(n: int, sr: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var blocks := n / 256 + 1
	var contour := PackedFloat32Array()
	contour.resize(blocks)
	for k in blocks:
		var t := float(k * 256) / sr
		contour[k] = 1.0 + 0.12 * sin(PI * clampf(t / 0.5, 0.0, 1.0)) - 0.15 * clampf((t - 0.35) / 1.0, 0.0, 1.0)
	var voices := AudioSynth.choir(n, sr, rng, 14, 115.0, 250.0, contour, 0.12)
	AudioSynth.filter(voices, AudioSynth.LP, 2500.0, 0.7, sr)
	var out := AudioSynth.formant(voices, [[320.0, 3.0, 1.0], [800.0, 4.0, 0.45], [2300.0, 5.0, 0.1]], sr)
	AudioSynth.normalize(out, 0.6)
	var wash := AudioSynth.formant(AudioSynth.pink(n, rng), [[350.0, 1.5, 1.0], [850.0, 2.0, 0.5]], sr)
	AudioSynth.normalize(wash, 0.3)
	AudioSynth.add_into(out, wash, 0, 1.0)
	for i in n:
		var t := float(i) / sr
		var e := 1.0 - exp(-t / 0.08)
		if t > 0.3:
			e *= exp(-(t - 0.3) / 0.45)
		out[i] *= e
	return out
