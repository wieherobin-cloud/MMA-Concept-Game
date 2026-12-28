class_name MenuSettings
extends RefCounted
## Display and audio options of the settings screen, persisted in `user://menu_settings.cfg`.
## Graphics quality is NOT stored here: it goes through the GameSettings autoload
## (`set_quality`, persisted by it in user://settings.cfg).
##
## File layout (ConfigFile):
##   [display] fullscreen: bool, vsync: bool
##   [audio]   master_volume: float (linear 0..1; the Master bus gets linear_to_db of it)
## `load_settings()` only overrides the values present in the file, so a fresh install keeps
## the project defaults (window mode / vsync from project.godot) until the player changes one.

const PATH := "user://menu_settings.cfg"
const VOLUME_STEP := 0.1
const SILENT_DB := -80.0

var path := PATH
var fullscreen := false
var vsync := true
var master_volume := 1.0
## Keys that came from the file or were changed (only these are applied by apply_saved()).
var _set_keys: Dictionary = {}


func _init(p_path: String = PATH) -> void:
	path = p_path


## Loads the file (if any). Returns true if a file was read.
func load_settings() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return false
	if cfg.has_section_key("display", "fullscreen"):
		fullscreen = bool(cfg.get_value("display", "fullscreen"))
		_set_keys[&"fullscreen"] = true
	if cfg.has_section_key("display", "vsync"):
		vsync = bool(cfg.get_value("display", "vsync"))
		_set_keys[&"vsync"] = true
	if cfg.has_section_key("audio", "master_volume"):
		master_volume = clampf(float(cfg.get_value("audio", "master_volume")), 0.0, 1.0)
		_set_keys[&"master_volume"] = true
	return true


func save_settings() -> Error:
	var cfg := ConfigFile.new()
	cfg.load(path)  # keep unknown sections
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("audio", "master_volume", master_volume)
	return cfg.save(path)


## Reads the live state (window mode, vsync, Master bus) as the starting values.
func read_current(window: Window) -> void:
	if window:
		fullscreen = window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN
	vsync = DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	var bus := AudioServer.get_bus_index(&"Master")
	if bus >= 0:
		var db := AudioServer.get_bus_volume_db(bus)
		master_volume = 0.0 if db <= SILENT_DB + 0.5 else clampf(db_to_linear(db), 0.0, 1.0)


func set_fullscreen(on: bool, window: Window = null) -> void:
	fullscreen = on
	_set_keys[&"fullscreen"] = true
	if window:
		apply_window(window)


func set_vsync(on: bool) -> void:
	vsync = on
	_set_keys[&"vsync"] = true
	apply_vsync()


func set_master_volume(v: float) -> void:
	master_volume = snappedf(clampf(v, 0.0, 1.0), 0.01)
	_set_keys[&"master_volume"] = true
	apply_audio()


static func volume_db(v: float) -> float:
	return SILENT_DB if v <= 0.001 else linear_to_db(v)


func apply_window(window: Window) -> void:
	if DisplayServer.get_name() == "headless" or window == null:
		return
	if fullscreen:
		window.mode = Window.MODE_FULLSCREEN
	elif window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		window.mode = Window.MODE_MAXIMIZED


func apply_vsync() -> void:
	if DisplayServer.get_name() == "headless":
		return
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)


func apply_audio() -> void:
	var bus := AudioServer.get_bus_index(&"Master")
	if bus >= 0:
		AudioServer.set_bus_volume_db(bus, volume_db(master_volume))


## Applies only the values that were loaded from the file or changed.
func apply_saved(window: Window) -> void:
	if _set_keys.has(&"fullscreen"):
		apply_window(window)
	if _set_keys.has(&"vsync"):
		apply_vsync()
	if _set_keys.has(&"master_volume"):
		apply_audio()
