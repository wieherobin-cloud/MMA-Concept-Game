extends SceneTree
## Renders every synthesized sound to build/audio/<name>_<variant>.wav, plus fight_demo.wav
## (a 17 s offline mix: bell, exchanges, takedown, ground and pound, KO, crowd), so the
## sounds can be auditioned outside the game.
##   Godot_v4.8-stable_win64_console.exe --headless --path godot --script res://scripts/audio/render_audio.gd

const OUT_DIR := "res://build/audio/"
const DEMO_RATE := 32000


func _initialize() -> void:
	var dir := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	var bank := AudioBank.new()
	var t0 := Time.get_ticks_msec()
	bank.build()
	print("AudioBank.build: %.0f ms" % bank.build_ms)
	var count := 0
	for sound: StringName in AudioBank.SPECS:
		for v in bank.variant_count(sound):
			var path := dir.path_join("%s_%d.wav" % [sound, v])
			var err := bank.get_stream(sound, v).save_to_wav(path)
			if err != OK:
				push_error("save failed %s: %d" % [path, err])
			count += 1
	var demo := _demo(bank)
	AudioSynth.to_wav(demo, DEMO_RATE).save_to_wav(dir.path_join("fight_demo.wav"))
	print("Wrote %d sounds + fight_demo.wav to %s in %d ms" % [count, dir, Time.get_ticks_msec() - t0])
	quit(0)


func _demo(bank: AudioBank) -> PackedFloat32Array:
	var out := AudioSynth.zeros(int(17.0 * DEMO_RATE))
	# Crowd: calm bed, the hyped bed fading in as the fight heats up.
	var calm := bank.render(&"crowd_calm", 0)
	var hype := bank.render(&"crowd_hype", 0)
	for i in out.size():
		var t := float(i) / DEMO_RATE
		var src := int(t * AudioBank.CROWD_RATE)
		var h := clampf((t - 5.0) / 6.0, 0.0, 1.0)
		out[i] += calm[src % calm.size()] * db_to_linear(AudioBank.db_of(&"crowd_calm")) * lerpf(1.0, 0.55, h)
		out[i] += hype[src % hype.size()] * db_to_linear(AudioBank.db_of(&"crowd_hype")) * pow(h, 1.3)
	var cues := [
		[0.3, &"bell_single", 0, 0.0],
		[1.5, &"whoosh_punch", 0, 0.0], [1.5, &"exhale", 0, 0.0],
		[2.0, &"punch_head", 0, -3.0], [2.0, &"exhale", 1, 0.0],
		[2.35, &"punch_head", 1, -1.0], [2.35, &"exhale", 2, 0.0],
		[2.9, &"block_glove", 0, 0.0], [3.3, &"block_glove", 1, -2.0],
		[3.8, &"kick_leg", 0, 0.0], [3.8, &"exhale", 3, 0.0],
		[4.6, &"whoosh_kick", 0, 0.0], [4.8, &"crowd_ooh", 0, -4.0],
		[5.6, &"punch_body", 0, 0.0], [6.0, &"kick_body", 1, 0.0],
		[6.6, &"block_kick", 0, 0.0],
		[7.2, &"punch_head_heavy", 0, 1.0], [7.3, &"crowd_roar", 0, -4.0],
		[8.3, &"slam", 0, 0.0], [8.4, &"crowd_roar", 1, -6.0],
		[9.0, &"scramble", 0, 0.0],
		[9.6, &"gnp_thud", 0, 0.0], [10.0, &"gnp_thud", 1, -1.0], [10.35, &"gnp_thud", 2, 0.0], [10.8, &"gnp_thud", 3, 1.0],
		[11.6, &"scramble", 1, 0.0], [12.2, &"knee", 0, 0.0],
		[13.0, &"kick_head", 0, 1.5], [13.25, &"body_fall", 0, 0.0], [13.1, &"crowd_roar", 0, 0.0],
		[14.6, &"bell_triple", 0, 0.0],
	]
	for c: Array in cues:
		var sound: StringName = c[1]
		var buf := bank.render(sound, c[2])
		var g := db_to_linear(AudioBank.db_of(sound) + float(c[3]))
		var rate := int((AudioBank.SPECS[sound] as Dictionary).rate)
		var start := int(float(c[0]) * DEMO_RATE)
		var step := float(rate) / DEMO_RATE
		var n := int(buf.size() / step)
		for i in n:
			if start + i >= out.size():
				break
			var x := i * step
			var k := int(x)
			var f := x - k
			var s := buf[k] if k + 1 >= buf.size() else lerpf(buf[k], buf[k + 1], f)
			out[start + i] += s * g
	# Roughly what the Master compressor + limiter do in game.
	for i in out.size():
		out[i] = tanh(out[i] * 1.2) * 0.95
	return out
