extends SceneTree
## Tiles PNGs into one contact sheet (no labels; files in name order, row-major).
##   Godot_console.exe --headless --path godot -s res://tools/qa/contact_sheet.gd -- <out.png> <cols> <in1.png> <in2.png> ...


func _init() -> void:
	var a := OS.get_cmdline_user_args()
	var out := a[0]
	var cols := int(a[1])
	var files := a.slice(2)
	var tw := 480
	var th := 270
	var rows := ceili(files.size() / float(cols))
	var sheet := Image.create(cols * (tw + 4), rows * (th + 4), false, Image.FORMAT_RGB8)
	sheet.fill(Color(0.1, 0.1, 0.1))
	for i in files.size():
		var img := Image.load_from_file(files[i])
		if img == null:
			continue
		img.convert(Image.FORMAT_RGB8)
		img.resize(tw, th, Image.INTERPOLATE_BILINEAR)
		sheet.blit_rect(img, Rect2i(0, 0, tw, th), Vector2i((i % cols) * (tw + 4), (i / cols) * (th + 4)))
	sheet.save_png(out)
	print("saved ", out, " ", files.size(), " tiles")
	quit()
