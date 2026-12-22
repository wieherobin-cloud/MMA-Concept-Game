class_name AudioSynth
extends RefCounted
## DSP building blocks for the procedural fight sounds (AudioBank). Everything works on mono
## PackedFloat32Array buffers and runs once at startup, so allocations are fine here. Inner
## loops use locals only (no calls per sample) because GDScript calls are slow.
## Randomness always comes from the RandomNumberGenerator passed in: same seed, same sound.

const LP := 0
const HP := 1
const BP := 2


static func zeros(n: int) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(n)
	b.fill(0.0)
	return b


static func white(n: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(n)
	for i in n:
		b[i] = rng.randf() * 2.0 - 1.0
	return b


## Pink noise (Paul Kellet's economy filter), roughly unit peak.
static func pink(n: int, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(n)
	var b0 := 0.0
	var b1 := 0.0
	var b2 := 0.0
	for i in n:
		var w := rng.randf() * 2.0 - 1.0
		b0 = 0.99765 * b0 + w * 0.0990460
		b1 = 0.96300 * b1 + w * 0.2965164
		b2 = 0.57000 * b2 + w * 1.0526913
		b[i] = (b0 + b1 + b2 + w * 0.1848) * 0.22
	return b


## RBJ biquad (LP / HP / constant-0-dB-peak BP), in place. Returns `buf` for chaining.
static func filter(buf: PackedFloat32Array, kind: int, fc: float, q: float, sr: float) -> PackedFloat32Array:
	fc = clampf(fc, 10.0, sr * 0.45)
	var w0 := TAU * fc / sr
	var cw := cos(w0)
	var alpha := sin(w0) / (2.0 * q)
	var b0: float
	var b1: float
	var b2: float
	match kind:
		LP:
			b0 = (1.0 - cw) * 0.5
			b1 = 1.0 - cw
			b2 = b0
		HP:
			b0 = (1.0 + cw) * 0.5
			b1 = -(1.0 + cw)
			b2 = b0
		_:
			b0 = alpha
			b1 = 0.0
			b2 = -alpha
	var a0 := 1.0 + alpha
	b0 /= a0
	b1 /= a0
	b2 /= a0
	var a1 := -2.0 * cw / a0
	var a2 := (1.0 - alpha) / a0
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	for i in buf.size():
		var x := buf[i]
		var y := b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		buf[i] = y
	return buf


## Band-pass whose centre follows `fcs` (one value per `block` samples), in place.
static func sweep_bp(buf: PackedFloat32Array, fcs: PackedFloat32Array, block: int, q: float, sr: float) -> PackedFloat32Array:
	var x1 := 0.0
	var x2 := 0.0
	var y1 := 0.0
	var y2 := 0.0
	var b0 := 0.0
	var a1 := 0.0
	var a2 := 0.0
	var n := buf.size()
	for i in n:
		if i % block == 0:
			var fc := clampf(fcs[mini(i / block, fcs.size() - 1)], 20.0, sr * 0.45)
			var w0 := TAU * fc / sr
			var alpha := sin(w0) / (2.0 * q)
			var a0 := 1.0 + alpha
			b0 = alpha / a0
			a1 = -2.0 * cos(w0) / a0
			a2 = (1.0 - alpha) / a0
		var x := buf[i]
		var y := b0 * x - b0 * x2 - a1 * y1 - a2 * y2
		x2 = x1
		x1 = x
		y2 = y1
		y1 = y
		buf[i] = y
	return buf


## Parallel band-passes (vowel formants): `formants` = [[fc, q, gain], ...]. Returns a new buffer.
static func formant(src: PackedFloat32Array, formants: Array, sr: float) -> PackedFloat32Array:
	var out := zeros(src.size())
	for f: Array in formants:
		var band := filter(src.duplicate(), BP, f[0], f[1], sr)
		add_into(out, band, 0, f[2])
	return out


## Multiplies by an attack ramp (linear), an optional hold and an exponential decay.
static func env_decay(buf: PackedFloat32Array, attack: float, tau: float, sr: float, hold := 0.0) -> PackedFloat32Array:
	var na := maxi(1, int(attack * sr))
	var nh := int(hold * sr)
	var k := exp(-1.0 / (tau * sr))
	var g := 1.0
	for i in buf.size():
		if i < na:
			buf[i] *= float(i) / na
		elif i < na + nh:
			pass
		else:
			g *= k
			buf[i] *= g
	return buf


static func add_into(dst: PackedFloat32Array, src: PackedFloat32Array, offset: int, gain: float) -> void:
	var n := mini(src.size(), dst.size() - offset)
	for i in n:
		dst[offset + i] += src[i] * gain


static func mul_into(dst: PackedFloat32Array, m: PackedFloat32Array) -> void:
	for i in mini(dst.size(), m.size()):
		dst[i] *= m[i]


## Sine whose pitch glides exponentially from f0 to f1, with an exponential amplitude decay:
## the low "thump" of an impact (a skin drum: the pitch drops as the tension falls).
static func thump(n: int, f0: float, f1: float, glide: float, tau: float, sr: float, attack := 0.0006) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(n)
	var ph := 0.0
	var kg := exp(-1.0 / (glide * sr))
	var kd := exp(-1.0 / (tau * sr))
	var df := f0 - f1
	var g := 1.0
	var na := maxi(1, int(attack * sr))
	for i in n:
		ph += TAU * (f1 + df) / sr
		df *= kg
		g *= kd
		var a := g if i >= na else g * float(i) / na
		b[i] = sin(ph) * a
	return b


## Filtered noise burst with an envelope (n samples).
static func burst(n: int, rng: RandomNumberGenerator, kind: int, fc: float, q: float, attack: float, tau: float, sr: float) -> PackedFloat32Array:
	var b := white(n, rng)
	filter(b, kind, fc, q, sr)
	if kind == BP:
		filter(b, BP, fc, q, sr)  # 4th order: a tighter, less hissy band
	return env_decay(b, attack, tau, sr)


## Smooth random curve in [-1, 1] (cosine interpolation between random points at `rate` Hz).
static func smooth_random(n: int, sr: float, rate: float, rng: RandomNumberGenerator) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(n)
	var seg := maxi(2, int(sr / rate))
	var a := rng.randf() * 2.0 - 1.0
	var c := rng.randf() * 2.0 - 1.0
	for i in n:
		var k := i % seg
		if k == 0 and i > 0:
			a = c
			c = rng.randf() * 2.0 - 1.0
		var t := float(k) / seg
		var w := 0.5 - 0.5 * cos(PI * t)
		b[i] = a + (c - a) * w
	return b


## Soft saturation tanh(k x) / tanh(k): rounds the peaks and adds density.
static func drive(buf: PackedFloat32Array, k: float) -> PackedFloat32Array:
	if k <= 0.0:
		return buf
	var norm := 1.0 / tanh(k)
	for i in buf.size():
		buf[i] = tanh(buf[i] * k) * norm
	return buf


## Linear fade of the last `sec` seconds (no click when a one-shot ends).
static func fade_out(buf: PackedFloat32Array, sec: float, sr: float) -> PackedFloat32Array:
	var n := buf.size()
	var m := mini(n, maxi(1, int(sec * sr)))
	for i in m:
		buf[n - m + i] *= 1.0 - float(i + 1) / m
	return buf


static func fade_in(buf: PackedFloat32Array, sec: float, sr: float) -> PackedFloat32Array:
	var m := mini(buf.size(), maxi(1, int(sec * sr)))
	for i in m:
		buf[i] *= float(i) / m
	return buf


static func peak(buf: PackedFloat32Array) -> float:
	var p := 0.0
	for v in buf:
		p = maxf(p, absf(v))
	return p


static func has_nan(buf: PackedFloat32Array) -> bool:
	for v in buf:
		if is_nan(v) or is_inf(v):
			return true
	return false


## Scales to the given peak (NaN-safe: a silent or broken buffer becomes silence).
static func normalize(buf: PackedFloat32Array, target: float) -> PackedFloat32Array:
	if has_nan(buf):
		buf.fill(0.0)
		return buf
	var p := peak(buf)
	if p > 1e-9:
		var g := target / p
		for i in buf.size():
			buf[i] *= g
	return buf


## Equal-power crossfade of the last `x` samples into the start: the result (size - x samples)
## loops without a seam.
static func make_loop(buf: PackedFloat32Array, x: int) -> PackedFloat32Array:
	var n := buf.size() - x
	var out := buf.slice(0, n)
	for i in x:
		var w := float(i) / x
		out[i] = buf[i] * sin(w * PI * 0.5) + buf[n + i] * cos(w * PI * 0.5)
	return out


## Many detuned "voices" (soft glottal-like pulses) for crowd vocals. `contour` is a pitch
## multiplier per 256 samples; each voice starts within `stagger` seconds with its own pitch,
## vibrato and level, so the sum is a chorus rather than one buzzing tone. gate_rate > 0 gives
## each voice random syllable-like on/off phrasing. Pitch and level update every 32 samples
## and the pulse shape comes from a table, which keeps this fast in GDScript.
static func choir(n: int, sr: float, rng: RandomNumberGenerator, count: int, f_lo: float, f_hi: float,
		contour: PackedFloat32Array, stagger: float, gate_rate := 0.0) -> PackedFloat32Array:
	const TABLE := 512
	var table := PackedFloat32Array()
	table.resize(TABLE + 1)
	for j in TABLE + 1:
		var p := float(j % TABLE) / TABLE
		var s := 0.0
		if p < 0.45:  # Rosenberg-like pulse: smooth opening, quicker close, then closed
			s = 0.5 - 0.5 * cos(PI * p / 0.45)
		elif p < 0.65:
			s = cos(0.5 * PI * (p - 0.45) / 0.2)
		table[j] = s - 0.4
	var out := zeros(n)
	var nc := contour.size() - 1
	for v in count:
		var f := f_lo * pow(f_hi / f_lo, rng.randf())
		var start := int(rng.randf() * stagger * sr)
		var vib_rate := rng.randf_range(4.0, 6.5) * TAU / sr * 32.0
		var vib_depth := rng.randf_range(0.006, 0.02)
		var drift := rng.randf_range(-0.04, 0.04)
		var amp := rng.randf_range(0.5, 1.0)
		var ph := rng.randf() * TABLE
		var vph := rng.randf() * TAU
		var ramp := int(rng.randf_range(0.04, 0.12) * sr)
		var gate: PackedFloat32Array
		var gated := gate_rate > 0.0
		if gated:
			gate = smooth_random((n >> 5) + 1, sr / 32.0, gate_rate * rng.randf_range(0.7, 1.4), rng)
		var inc := 0.0
		var a := 0.0
		for i in range(start, n):
			if (i - start) & 31 == 0:
				var t := float(i - start) / n
				inc = f * contour[mini(i >> 8, nc)] * (1.0 + drift * t + vib_depth * sin(vph)) / sr * TABLE
				vph += vib_rate
				a = amp
				if i - start < ramp:
					a *= float(i - start) / ramp
				if gated:
					a *= clampf(gate[i >> 5] * 1.5 + 0.4, 0.0, 1.0)
			ph += inc
			if ph >= TABLE:
				ph -= TABLE
			var j := int(ph)
			out[i] += (table[j] + (table[j + 1] - table[j]) * (ph - j)) * a
	return out


## Applause: short band-passed noise grains (claps) at random times.
static func claps(n: int, sr: float, rng: RandomNumberGenerator, density: float, t0: float, t1: float) -> PackedFloat32Array:
	var out := zeros(n)
	var count := int(density * (t1 - t0))
	var glen := int(0.03 * sr)
	var k := exp(-1.0 / (0.005 * sr))
	for c in count:
		var at := int(rng.randf_range(t0, t1) * sr)
		var a := rng.randf_range(0.3, 1.0)
		var g := 1.0
		for i in glen:
			if at + i >= n:
				break
			out[at + i] += (rng.randf() * 2.0 - 1.0) * a * g
			g *= k
	filter(out, HP, 700.0, 0.7, sr)
	filter(out, BP, 1600.0, 0.6, sr)
	return out


## Fan whistles: a sine with a rising-then-falling pitch and vibrato.
static func whistles(n: int, sr: float, rng: RandomNumberGenerator, count: int, t0: float, t1: float) -> PackedFloat32Array:
	var out := zeros(n)
	for w in count:
		var start := int(rng.randf_range(t0, t1) * sr)
		var dur := int(rng.randf_range(0.35, 0.8) * sr)
		var f := rng.randf_range(2100.0, 3100.0)
		var bend := rng.randf_range(0.06, 0.18)
		var ph := 0.0
		var amp := rng.randf_range(0.4, 1.0)
		for i in dur:
			if start + i >= n:
				break
			var t := float(i) / dur
			var fi := f * (1.0 + bend * sin(PI * t) + 0.012 * sin(TAU * 6.0 * i / sr))
			ph += TAU * fi / sr
			var e := sin(PI * t)
			out[start + i] += sin(ph) * e * e * amp
	return out


## Float buffer -> 16-bit AudioStreamWAV. `stereo_shift` > 0 makes a stereo stream whose
## right channel is the same (looping) buffer shifted by that many samples: decorrelated
## noise, so a mono bed gets width for free.
static func to_wav(buf: PackedFloat32Array, sr: int, loop := false, stereo_shift := 0) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = sr
	var n := buf.size()
	var data := PackedByteArray()
	if stereo_shift > 0:
		w.stereo = true
		data.resize(n * 4)
		for i in n:
			data.encode_s16(i * 4, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
			data.encode_s16(i * 4 + 2, int(clampf(buf[(i + stereo_shift) % n], -1.0, 1.0) * 32767.0))
	else:
		data.resize(n * 2)
		for i in n:
			data.encode_s16(i * 2, int(clampf(buf[i], -1.0, 1.0) * 32767.0))
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = n
	return w
