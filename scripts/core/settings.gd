extends Node
## Persisted player preferences. Owned by the "Settings" autoload.

signal changed

const SAVE_PATH := "user://settings.cfg"
const DEFAULT_MAP_SIZE := 64
const MIN_MAP_SIZE := 48
const MAX_MAP_SIZE := 256

var master_volume := 0.8
var fullscreen := false
var map_size := DEFAULT_MAP_SIZE
var map_seed := 0


func _ready() -> void:
	load_settings()
	_apply_audio()
	_apply_video()


func load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SAVE_PATH) == OK:
		master_volume = clampf(float(config.get_value("audio", "master_volume", master_volume)), 0.0, 1.0)
		fullscreen = bool(config.get_value("video", "fullscreen", fullscreen))
		map_size = clampi(int(config.get_value("game", "map_size", map_size)), MIN_MAP_SIZE, MAX_MAP_SIZE)
		map_seed = int(config.get_value("game", "map_seed", map_seed))
	if OS.has_feature("web"):
		# The browser owns fullscreen on the web build.
		fullscreen = false


func save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "master_volume", master_volume)
	config.set_value("video", "fullscreen", fullscreen)
	config.set_value("game", "map_size", map_size)
	config.set_value("game", "map_seed", map_seed)
	config.save(SAVE_PATH)


func set_master_volume(value: float) -> void:
	master_volume = clampf(value, 0.0, 1.0)
	_apply_audio()
	save_settings()
	changed.emit()


func set_fullscreen(value: bool) -> void:
	fullscreen = value
	_apply_video()
	save_settings()
	changed.emit()


## The map generator has no fixed 64-cell limit. The menu offers every whole
## size up to the browser/mobile budget, and these sizes drive the camera,
## water and chunks.
func set_map_size(value: int) -> void:
	map_size = clampi(value, MIN_MAP_SIZE, MAX_MAP_SIZE)
	save_settings()
	changed.emit()


## The city keeps its seed between sessions, so a saved road network can be
## loaded again. New Map replaces it with a new random seed.
func set_map_seed(value: int) -> void:
	map_seed = maxi(value, 0)
	save_settings()
	changed.emit()


func _apply_audio() -> void:
	var bus := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(bus, linear_to_db(master_volume) if master_volume > 0.0001 else -80.0)


func _apply_video() -> void:
	if OS.has_feature("web"):
		return
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(mode)
