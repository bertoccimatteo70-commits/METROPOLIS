class_name CityHud
extends CanvasLayer
## Map readout and actions. It talks to the camera and reports map state; the
## city scene owns the actual generation.

signal menu_requested
signal new_map_requested

@onready var _title: Label = %Title
@onready var _tile_label: Label = %TileLabel
@onready var _seed_label: Label = %SeedLabel
@onready var _zoom_label: Label = %ZoomLabel
@onready var _chunk_label: Label = %ChunkLabel
@onready var _hint: Label = %Hint
@onready var _menu_button: Button = %MenuButton
@onready var _new_map_button: Button = %NewMapButton

var _rig: IsometricCameraRig
var _generating := false


func _ready() -> void:
	$Root.theme = UiTheme.build()
	_menu_button.pressed.connect(_on_menu_pressed)
	_new_map_button.pressed.connect(_on_new_map_pressed)
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	set_process(false)


func bind(rig: Node3D) -> void:
	_rig = rig
	set_process(true)
	_refresh()


func _process(_delta: float) -> void:
	_refresh()


func _refresh() -> void:
	if _rig == null:
		return
	var target: Vector3 = _rig.get_target_position()
	var size: Vector2i = _rig.get_map_size()
	var tile_x := clampi(int(floor(target.x + size.x * 0.5)), 0, size.x - 1)
	var tile_y := clampi(int(floor(target.z + size.y * 0.5)), 0, size.y - 1)
	_tile_label.text = "TILE %02d,%02d" % [tile_x, tile_y]
	_zoom_label.text = "ZOOM %d%%" % roundi(_rig.get_zoom_percent())


func set_map_info(seed_value: int, width: int, height: int) -> void:
	_seed_label.text = "SEED %06d · %d × %d" % [seed_value, width, height]
	_seed_label.tooltip_text = "Seed %d · map %d × %d cells" % [seed_value, width, height]


func set_generating(active: bool) -> void:
	_generating = active
	_new_map_button.disabled = active
	_new_map_button.text = "Generating…" if active else "New Map"
	if active:
		_seed_label.text = "GENERATING 0%"


func set_generation_progress(percent: int) -> void:
	if _generating:
		_seed_label.text = "GENERATING %d%%" % percent


## Loaded chunks change as the camera moves, so this is a live streaming readout.
func set_chunk_info(loaded: int, total: int) -> void:
	_chunk_label.text = "CHUNKS %d/%d" % [loaded, total]


func _on_new_map_pressed() -> void:
	new_map_requested.emit()


## The 1280-wide design shrinks a lot in a phone browser. On a narrow window
## the small readouts get their own larger sizes so seed, chunks and zoom stay
## legible without moving or hiding working controls.
func _apply_responsive_layout() -> void:
	var window_width := _window_width()
	var compact := window_width < 900
	_title.add_theme_font_size_override("font_size", 28 if compact else 15)
	_tile_label.add_theme_font_size_override("font_size", 20 if compact else 12)
	_seed_label.add_theme_font_size_override("font_size", 22 if compact else 11)
	_hint.add_theme_font_size_override("font_size", 18 if compact else 11)
	_chunk_label.add_theme_font_size_override("font_size", 20 if compact else 11)
	_zoom_label.add_theme_font_size_override("font_size", 20 if compact else 11)
	_seed_label.add_theme_color_override("font_color", UiTheme.MUTED)
	_tile_label.add_theme_color_override("font_color", UiTheme.MUTED)
	_hint.text = "DRAG / WASD · WHEEL / PINCH · ESC" if compact else "DRAG / WASD TO PAN  ·  WHEEL / PINCH / +− TO ZOOM  ·  ESC FOR MENU"


## The project uses a 1280-wide canvas. On the web the real CSS width is the
## only reliable phone signal, because the stretched viewport still reports
## 1280. Android and desktop use the window size.
func _window_width() -> int:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var bridge = Engine.get_singleton("JavaScriptBridge")
		var value = bridge.eval("window.innerWidth")
		if value != null:
			return int(value)
	var width := DisplayServer.window_get_size().x
	if width <= 0:
		width = int(get_viewport().get_visible_rect().size.x)
	return width


func _on_menu_pressed() -> void:
	menu_requested.emit()
