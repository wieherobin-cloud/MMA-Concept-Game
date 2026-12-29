class_name StrikeTrack
extends RefCounted
## Key poses of one strike on a smooth curve: stance -> load -> drive -> contact -> through ->
## back -> stance. Built once by StrikePoses, sampled every frame by FighterAnimator.
##
## Keys are deltas from the stance, one Vector3 per channel (FighterPose; hands relative to the
## chest and the kicking foot relative to its hip, see StrikePoses.to_track), at times in seconds
## of the unhurried strike (time scale 1, StrikeContact.time_at). Between the keys runs a cubic
## Hermite curve with PCHIP slopes: it passes through the keys without stopping, never
## overshoots them, and rests at turning points (load, through). Only the striking limb gets
## its own slope at the contact: it is still fast there.
##
## `fit`: how much of the fit to the opponent (StrikeContact) each key carries: x = striking
## limb, y = hips, z = feet, w = weight of the follow-through.

var times := PackedFloat32Array()
var keys: Array[PackedVector3Array] = []
var slopes: Array[PackedVector3Array] = []
## Index of the contact key.
var contact := 0
var fit := PackedVector4Array()
var _fit_m := PackedVector4Array()
var _limb := PackedInt32Array()


func add(t: float, key: PackedVector3Array, fit_w := Vector4.ZERO) -> void:
	times.append(t)
	keys.append(key)
	fit.append(fit_w)


func length() -> float:
	return times[times.size() - 1]


## Computes the slopes. `limb` = channels of the striking limb, which cross the contact key at
## `speed` x their average speed on the way in.
func finish(limb: PackedInt32Array, speed: float) -> void:
	var n := times.size()
	var ch := keys[0].size()
	slopes.clear()
	_limb = limb
	_fit_m.resize(n)
	for i in n:
		var m := PackedVector3Array()
		m.resize(ch)
		_fit_m[i] = Vector4.ZERO
		if i > 0 and i < n - 1:
			var h0 := times[i] - times[i - 1]
			var h1 := times[i + 1] - times[i]
			for c in ch:
				var d0 := (keys[i][c] - keys[i - 1][c]) / h0
				var d1 := (keys[i + 1][c] - keys[i][c]) / h1
				m[c] = Vector3(_pchip(d0.x, d1.x, h0, h1), _pchip(d0.y, d1.y, h0, h1), _pchip(d0.z, d1.z, h0, h1))
				if i == contact and limb.has(c):
					m[c] = d0 * speed
			var f0 := (fit[i] - fit[i - 1]) / h0
			var f1 := (fit[i + 1] - fit[i]) / h1
			_fit_m[i] = Vector4(_pchip(f0.x, f1.x, h0, h1), _pchip(f0.y, f1.y, h0, h1),
					_pchip(f0.z, f1.z, h0, h1), _pchip(f0.w, f1.w, h0, h1))
		slopes.append(m)


static func _pchip(d0: float, d1: float, h0: float, h1: float) -> float:
	if d0 * d1 <= 0.0:
		return 0.0
	var w1 := 2.0 * h1 + h0
	var w2 := h1 + 2.0 * h0
	return (w1 + w2) / (w1 / d0 + w2 / d1)


## Writes the curve at time `t` into `out` (as many channels as the keys have) and returns the
## fit weights. `stopped`: the limb does not run on past the contact at its own speed (a sole that
## he stands against), it goes from rest into the follow-through.
func sample(t: float, out: PackedVector3Array, stopped := false) -> Vector4:
	var i := _at(t)
	var h := times[i + 1] - times[i]
	var x := clampf((t - times[i]) / h, 0.0, 1.0)
	var x2 := x * x
	var x3 := x2 * x
	var h01 := 3.0 * x2 - 2.0 * x3
	var h00 := 1.0 - h01
	var h10 := (x3 - 2.0 * x2 + x) * h
	var h11 := (x3 - x2) * h
	var a := keys[i]
	var b := keys[i + 1]
	var ma := slopes[i]
	var mb := slopes[i + 1]
	for c in a.size():
		out[c] = a[c] * h00 + ma[c] * h10 + b[c] * h01 + mb[c] * h11
	if stopped and i == contact:
		for c in _limb:
			out[c] -= ma[c] * h10
	return fit[i] * h00 + _fit_m[i] * h10 + fit[i + 1] * h01 + _fit_m[i + 1] * h11


## Only the fit weights at time `t`.
func fit_at(t: float) -> Vector4:
	var i := _at(t)
	var h := times[i + 1] - times[i]
	var x := clampf((t - times[i]) / h, 0.0, 1.0)
	var h01 := x * x * (3.0 - 2.0 * x)
	return fit[i] * (1.0 - h01) + _fit_m[i] * (x * (x - 1.0) * (x - 1.0) * h) + fit[i + 1] * h01 \
			+ _fit_m[i + 1] * (x * x * (x - 1.0) * h)


func _at(t: float) -> int:
	var i := 0
	while i < times.size() - 2 and t >= times[i + 1]:
		i += 1
	return i
