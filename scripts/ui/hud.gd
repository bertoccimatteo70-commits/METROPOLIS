extends CanvasLayer

signal menu_requested

@onready var _tile_label: Label = %TileLabel
@onready var _zoom_label: Label = %ZoomLabel
@onready var _menu_button: Button = %MenuButton

var _rig: Node3D


func _ready() -> void:
	$Root.theme = UiTheme.build()
	_menu_button.pressed.connect(_on_menu_pressed)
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
	var half := int(_rig.grid_size) / 2
	var tile_x := clampi(int(floor(target.x)) + half, 0, int(_rig.grid_size) - 1)
	var tile_y := clampi(int(floor(target.z)) + half, 0, int(_rig.grid_size) - 1)
	_tile_label.text = "TILE %02d,%02d" % [tile_x, tile_y]
	_zoom_label.text = "ZOOM %d%%" % roundi(_rig.get_zoom_percent())


func _on_menu_pressed() -> void:
	menu_requested.emit()
