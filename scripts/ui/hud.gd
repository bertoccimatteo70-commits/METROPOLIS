class_name CityHud
extends CanvasLayer
## Map readout and actions. It talks to the camera and reports map state; the
## city scene owns the actual generation.

signal menu_requested
signal new_map_requested

@onready var _tile_label: Label = %TileLabel
@onready var _seed_label: Label = %SeedLabel
@onready var _zoom_label: Label = %ZoomLabel
@onready var _menu_button: Button = %MenuButton
@onready var _new_map_button: Button = %NewMapButton

var _rig: IsometricCameraRig
var _generating := false


func _ready() -> void:
	$Root.theme = UiTheme.build()
	_menu_button.pressed.connect(_on_menu_pressed)
	_new_map_button.pressed.connect(_on_new_map_pressed)
	set_process(false)


func bind(rig: IsometricCameraRig) -> void:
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


func set_generating(active: bool) -> void:
	_generating = active
	_new_map_button.disabled = active
	_new_map_button.text = "Generating…" if active else "New Map"
	if active:
		_seed_label.text = "GENERATING 0%"


func set_generation_progress(percent: int) -> void:
	if _generating:
		_seed_label.text = "GENERATING %d%%" % percent


func _on_new_map_pressed() -> void:
	new_map_requested.emit()


func _on_menu_pressed() -> void:
	menu_requested.emit()
