extends SceneTree
## Paints where a fighter's skin shows the marks of a fight: one channel per region of FightMarks
## (1 in the middle of the region, 0 at its edge, with an uneven outline), from the rest pose of
## the model, so every fighter gets the same regions on his own texture layout:
##   godot --headless --path godot --script res://tools/marks/bake_marks.gd -- [fighter ...]
## Writes assets/characters/<id>/<id>_<head|body>_marks_<a|b>.png (where a mark shows) and
## <id>_head_swell_<a|b>.png (how high the skin swells there), about 20 s per fighter.
## Run it again (then `--import`) after a change to the regions below or to a model's layout.

const OUT := "res://assets/characters"
## Model part and size of its sheets.
const PARTS := { "head": ["Face", Vector2i(1024, 512)], "body": ["Body", Vector2i(1024, 1024)] }
const SWELL_SIZE := Vector2i(256, 128)
## Texels the regions reach over the edge of a chart (filtering, mipmaps).
const BLEED := 5
## How far the noise pushes the outline of a region in and out (share of its size), and its scale (1/m).
const ROUGH := 0.38
const NOISE := { "head": 55.0, "body": 17.0 }

## Regions in the order of FightMarks.Region: blobs [centre, radii, strength] in metres in the rest
## pose (arms out, face +Z, the fighter's left is +X). A right-hand region is its left one mirrored.
const EYE := [
	[Vector3(0.035, 1.681, 0.072), Vector3(0.034, 0.024, 0.036), 1.0],
	[Vector3(0.043, 1.713, 0.068), Vector3(0.028, 0.016, 0.034), 0.75],
	[Vector3(0.050, 1.670, 0.055), Vector3(0.034, 0.026, 0.040), 0.9],
	[Vector3(0.036, 1.704, 0.080), Vector3(0.028, 0.014, 0.024), 0.8],
]
const NOSE := [
	[Vector3(0.002, 1.685, 0.086), Vector3(0.022, 0.026, 0.034), 1.0],
	[Vector3(0.0, 1.662, 0.101), Vector3(0.026, 0.018, 0.034), 0.65],
	[Vector3(0.022, 1.674, 0.079), Vector3(0.022, 0.018, 0.026), 0.6],
	[Vector3(-0.020, 1.677, 0.079), Vector3(0.022, 0.018, 0.026), 0.6],
]
const MOUTH := [
	[Vector3(0.008, 1.626, 0.092), Vector3(0.034, 0.018, 0.036), 0.75],
	[Vector3(0.010, 1.602, 0.083), Vector3(0.030, 0.022, 0.034), 0.8],
]
const SIDE := [
	[Vector3(0.058, 1.676, 0.034), Vector3(0.036, 0.032, 0.050), 1.0],
	[Vector3(0.066, 1.714, 0.026), Vector3(0.034, 0.030, 0.040), 0.75],
	[Vector3(0.080, 1.682, -0.020), Vector3(0.030, 0.040, 0.034), 0.8],
]
const JAW := [
	[Vector3(0.053, 1.630, 0.026), Vector3(0.034, 0.036, 0.048), 1.0],
	[Vector3(0.037, 1.608, 0.056), Vector3(0.028, 0.024, 0.034), 0.8],
]
const RIBS := [
	[Vector3(0.145, 1.165, 0.015), Vector3(0.085, 0.130, 0.120), 1.0],
	[Vector3(0.120, 1.085, 0.055), Vector3(0.075, 0.085, 0.090), 0.85],
]
const BELLY := [
	[Vector3(0.006, 1.125, 0.100), Vector3(0.105, 0.090, 0.095), 1.0],
	[Vector3(0.022, 1.215, 0.110), Vector3(0.080, 0.070, 0.090), 0.9],
]
const CHEST := [
	[Vector3(0.058, 1.365, 0.100), Vector3(0.090, 0.062, 0.090), 0.9],
	[Vector3(-0.050, 1.335, 0.100), Vector3(0.090, 0.068, 0.090), 1.0],
]
const THIGH := [
	[Vector3(0.172, 0.560, -0.035), Vector3(0.070, 0.125, 0.095), 1.0],
	[Vector3(0.140, 0.555, 0.030), Vector3(0.060, 0.095, 0.070), 0.75],
	[Vector3(0.165, 0.380, -0.065), Vector3(0.045, 0.090, 0.065), 0.65],
]
const ARM := [
	[Vector3(0.535, 1.492, -0.078), Vector3(0.105, 0.056, 0.070), 1.0],
	[Vector3(0.480, 1.470, -0.110), Vector3(0.080, 0.055, 0.055), 0.8],
]
## Sheet -> four channels: [blobs, side] (side -1 = mirrored).
const SHEETS := {
	"head_a": [[EYE, 1], [EYE, -1], [NOSE, 1], [MOUTH, 1]],
	"head_b": [[SIDE, 1], [SIDE, -1], [JAW, 1], [JAW, -1]],
	"body_a": [[RIBS, 1], [RIBS, -1], [BELLY, 1], [CHEST, 1]],
	"body_b": [[THIGH, 1], [THIGH, -1], [ARM, 1], [ARM, -1]],
}

## Swelling around an eye: a flat pad from the cheekbone up to the lower lid, and the fold over the
## upper lid. The lids themselves hardly swell (LID): blown up they look like a second eyeball.
const EYE_SWELL := [
	[Vector3(0.037, 1.667, 0.072), Vector3(0.040, 0.032, 0.046), 0.9],
	[Vector3(0.056, 1.676, 0.055), Vector3(0.030, 0.026, 0.038), 0.6],
	[Vector3(0.038, 1.711, 0.082), Vector3(0.032, 0.020, 0.036), 1.0],
]
const LID := [Vector2(0.0318, 1.6920), Vector2(0.0190, 0.0115)]
## Swelling of the head by sheet, like SHEETS. The other regions swell where they are marked.
const SWELLINGS := {
	"swell_a": [[EYE_SWELL, 1], [EYE_SWELL, -1], [NOSE, 1], [MOUTH, 1]],
	"swell_b": [[SIDE, 1], [SIDE, -1], [JAW, 1], [JAW, -1]],
}

var _noise := FastNoiseLite.new()


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var ids: Array = Array(args) if not args.is_empty() else ["striker", "wrestler", "bjj"]
	for id: String in ids:
		var model := (load("%s/%s/%s.glb" % [OUT, id, id]) as PackedScene).instantiate()
		for part: String in PARTS:
			var mi := model.find_child(PARTS[part][0], true, false) as MeshInstance3D
			var arrays := mi.mesh.surface_get_arrays(0)
			_part(id, part + "_marks_", arrays, PARTS[part][1], _value.bind(SHEETS[part + "_a"]), _value.bind(SHEETS[part + "_b"]))
			if part == "head":
				_part(id, "head_swell_", arrays, SWELL_SIZE, _height.bind(SWELLINGS["swell_a"]), _height.bind(SWELLINGS["swell_b"]))
		model.free()
	quit()


## Paints the sheets `sheet` + "a" and "b"; `paint_a` and `paint_b` give the colour at a point of the skin.
func _part(id: String, sheet: String, arrays: Array, size: Vector2i, paint_a: Callable, paint_b: Callable) -> void:
	var part := sheet.get_slice("_", 0)
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.fractal_octaves = 3
	_noise.frequency = NOISE[part]
	_noise.seed = hash(id + part)
	var pos: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var tri: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var a := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var b := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	a.fill(Color(0, 0, 0, 0))
	b.fill(Color(0, 0, 0, 0))
	var seen := PackedByteArray()
	seen.resize(size.x * size.y)
	for t in range(0, tri.size(), 3):
		_triangle([pos[tri[t]], pos[tri[t + 1]], pos[tri[t + 2]]],
				[uv[tri[t]] * Vector2(size), uv[tri[t + 1]] * Vector2(size), uv[tri[t + 2]] * Vector2(size)], size, a, b, seen, paint_a, paint_b)
	_bleed(a, b, seen, size)
	for s: Array in [["a", a], ["b", b]]:
		var img: Image = s[1]
		var path := "%s/%s/%s_%s%s.png" % [OUT, id, id, sheet, s[0]]
		img.save_png(ProjectSettings.globalize_path(path))
		print(path)


func _triangle(p: Array, q: Array, size: Vector2i, a: Image, b: Image, seen: PackedByteArray, paint_a: Callable, paint_b: Callable) -> void:
	var q0: Vector2 = q[0]
	var e1: Vector2 = q[1] - q0
	var e2: Vector2 = q[2] - q0
	var area := e1.cross(e2)
	if absf(area) < 1e-9:
		return
	var lo := q0.min(q[1]).min(q[2])
	var hi := q0.max(q[1]).max(q[2])
	for y in range(maxi(0, floori(lo.y - 0.5)), mini(size.y - 1, ceili(hi.y - 0.5)) + 1):
		for x in range(maxi(0, floori(lo.x - 0.5)), mini(size.x - 1, ceili(hi.x - 0.5)) + 1):
			var d := Vector2(x + 0.5, y + 0.5) - q0
			var u := d.cross(e2) / area
			var v := e1.cross(d) / area
			if u < -0.02 or v < -0.02 or u + v > 1.02:
				continue
			if seen[y * size.x + x] == 1:
				continue
			seen[y * size.x + x] = 1
			var at: Vector3 = p[0] + (p[1] - p[0]) * u + (p[2] - p[0]) * v
			a.set_pixel(x, y, paint_a.call(at))
			b.set_pixel(x, y, paint_b.call(at))


func _value(at: Vector3, sheet: Array) -> Color:
	var out := Color(0, 0, 0, 0)
	for c in 4:
		var side: int = sheet[c][1]
		var local := Vector3(at.x * side, at.y, at.z)
		var best := 0.0
		for blob: Array in sheet[c][0]:
			var d := ((local - (blob[0] as Vector3)) / (blob[1] as Vector3)).length()
			if d < 1.6:
				best = maxf(best, float(blob[2]) * (1.0 - d * (1.0 + ROUGH * _noise.get_noise_3dv(at))))
		out[c] = best
	return out


## Height of the swelling, 1 = as high as the region gets: smooth, without the uneven outline.
func _height(at: Vector3, sheet: Array) -> Color:
	var out := Color(0, 0, 0, 0)
	for c in 4:
		var side: int = sheet[c][1]
		var local := Vector3(at.x * side, at.y, at.z)
		var sum := 0.0
		for blob: Array in sheet[c][0]:
			var d := ((local - (blob[0] as Vector3)) / (blob[1] as Vector3)).length_squared()
			if d < 1.0:
				sum += pow(float(blob[2]) * (1.0 - d) * (1.0 - d), 3.0)
		var h := minf(pow(sum, 1.0 / 3.0), 1.0)
		if sheet[c][0] == EYE_SWELL:
			h *= smoothstep(0.50, 1.25, ((Vector2(local.x, local.y) - (LID[0] as Vector2)) / (LID[1] as Vector2)).length())
		out[c] = h
	return out


## Carries the values over the edge of the charts.
func _bleed(a: Image, b: Image, seen: PackedByteArray, size: Vector2i) -> void:
	for n in BLEED:
		var was := seen.duplicate()
		for y in size.y:
			for x in size.x:
				if was[y * size.x + x] == 1:
					continue
				for o: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					var r := Vector2i(x, y) + o
					if r.x >= 0 and r.y >= 0 and r.x < size.x and r.y < size.y and was[r.y * size.x + r.x] == 1:
						a.set_pixel(x, y, a.get_pixelv(r))
						b.set_pixel(x, y, b.get_pixelv(r))
						seen[y * size.x + x] = 1
						break
