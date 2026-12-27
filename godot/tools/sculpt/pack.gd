extends SceneTree
## Copies the assembled fighters into the project: models as they are, painted sheets as WebP.
##   Godot --headless --path godot --script res://tools/sculpt/pack.gd -- <folder of assemble.mjs> [fighter ...]

const OUT := "res://assets/characters"
const QUALITY := { "albedo": 0.95, "normal": 0.97, "orm": 0.92 }


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var src := args[0]
	var ids: Array = args.slice(1) if args.size() > 1 else ["striker", "wrestler", "bjj"]
	var total := 0
	for id: String in ids:
		var dir := "%s/%s" % [OUT, id]
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
		DirAccess.copy_absolute("%s/%s.glb" % [src, id], ProjectSettings.globalize_path("%s/%s.glb" % [dir, id]))
		total += _size("%s/%s.glb" % [dir, id])
		for part: String in ["body", "head", "gear"]:
			for kind: String in QUALITY:
				var img := Image.load_from_file("%s/%s_%s_%s.png" % [src, id, part, kind])
				img.convert(Image.FORMAT_RGB8)
				var to := "%s/%s_%s_%s.webp" % [dir, id, part, kind]
				img.save_webp(to, true, QUALITY[kind])
				var back := Image.load_from_file(ProjectSettings.globalize_path(to))
				total += _size(to)
				print("%-32s %6.0f KB  psnr %.1f" % [to.get_file(), _size(to) / 1024.0, _psnr(img, back)])
	print("PACKED %.1f MB" % (total / 1e6))
	quit()


static func _size(p: String) -> int:
	return FileAccess.get_file_as_bytes(p).size()


static func _psnr(a: Image, b: Image) -> float:
	var e := 0.0
	var n := 0
	for y in range(0, a.get_height(), 13):
		for x in range(0, a.get_width(), 11):
			var p := a.get_pixel(x, y)
			var q := b.get_pixel(x, y)
			e += (p.r - q.r) ** 2 + (p.g - q.g) ** 2 + (p.b - q.b) ** 2
			n += 3
	return -10.0 * log(maxf(e / n, 1e-12)) / log(10.0)
