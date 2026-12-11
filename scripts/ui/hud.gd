class_name CityHud
extends CanvasLayer
## Map readout and the roadworks dock. It reports player intent; the city owns
## the road system and decides what happens.

signal menu_requested
signal new_map_requested
signal road_tool_selected(tool: int)
signal road_class_selected(road_class: int)
signal road_cancel_requested
signal road_save_requested
signal road_load_requested

const BLOCKED_COLOR := Color("ff7b6e")

@onready var _title: Label = %Title
@onready var _tile_label: Label = %TileLabel
@onready var _seed_label: Label = %SeedLabel
@onready var _zoom_label: Label = %ZoomLabel
@onready var _chunk_label: Label = %ChunkLabel
@onready var _hint: Label = %Hint
@onready var _menu_button: Button = %MenuButton
@onready var _new_map_button: Button = %NewMapButton

@onready var _dock: PanelContainer = %Dock
@onready var _road_stats: Label = %RoadStats
@onready var _straight_button: Button = %StraightButton
@onready var _curve_button: Button = %CurveButton
@onready var _roundabout_button: Button = %RoundaboutButton
@onready var _demolish_button: Button = %DemolishButton
@onready var _street_button: Button = %StreetButton
@onready var _avenue_button: Button = %AvenueButton
@onready var _stage_label: Label = %StageLabel
@onready var _cost_label: Label = %CostLabel
@onready var _length_label: Label = %LengthLabel
@onready var _valid_label: Label = %ValidLabel
@onready var _cancel_button: Button = %CancelButton
@onready var _save_button: Button = %SaveButton
@onready var _load_button: Button = %LoadButton
@onready var _dock_hint: Label = %DockHint
@onready var _toast_panel: PanelContainer = %Toast
@onready var _toast_label: Label = %ToastLabel

var _rig: IsometricCameraRig
var _generating := false
var _roads_enabled := false
var _can_cancel := false
var _suppress_tool_signals := false
var _toast_tween: Tween


func _ready() -> void:
	$Root.theme = UiTheme.build()
	_menu_button.pressed.connect(_on_menu_pressed)
	_new_map_button.pressed.connect(_on_new_map_pressed)
	_straight_button.toggled.connect(func(on: bool) -> void: _on_tool_toggled(on, RoadSystem.Tool.STRAIGHT))
	_curve_button.toggled.connect(func(on: bool) -> void: _on_tool_toggled(on, RoadSystem.Tool.CURVE))
	_roundabout_button.toggled.connect(func(on: bool) -> void: _on_tool_toggled(on, RoadSystem.Tool.ROUNDABOUT))
	_demolish_button.toggled.connect(func(on: bool) -> void: _on_tool_toggled(on, RoadSystem.Tool.DEMOLISH))
	_street_button.toggled.connect(func(on: bool) -> void:
		if on and not _suppress_tool_signals:
			road_class_selected.emit(RoadNetwork.CLASS_STREET)
	)
	_avenue_button.toggled.connect(func(on: bool) -> void:
		if on and not _suppress_tool_signals:
			road_class_selected.emit(RoadNetwork.CLASS_AVENUE)
	)
	_cancel_button.pressed.connect(func() -> void: road_cancel_requested.emit())
	_save_button.pressed.connect(func() -> void: road_save_requested.emit())
	_load_button.pressed.connect(func() -> void: road_load_requested.emit())
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	_set_pressed_state(RoadSystem.Tool.NONE, RoadNetwork.CLASS_STREET)
	set_roads_enabled(false)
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
	set_roads_enabled(not active)
	if active:
		_seed_label.text = "GENERATING 0%"
		_stage_label.text = "GENERATING MAP…"
		_cost_label.text = "COST —"
		_length_label.text = "LENGTH —"
		_valid_label.text = "WAIT"
		_valid_label.add_theme_color_override("font_color", UiTheme.MUTED)
		_cancel_button.disabled = true


func set_generation_progress(percent: int) -> void:
	if _generating:
		_seed_label.text = "GENERATING %d%%" % percent


## Loaded chunks change as the camera moves, so this is a live streaming readout.
func set_chunk_info(loaded: int, total: int) -> void:
	_chunk_label.text = "CHUNKS %d/%d" % [loaded, total]


func set_roads_enabled(enabled: bool) -> void:
	_roads_enabled = enabled
	for button in [_straight_button, _curve_button, _roundabout_button, _demolish_button, _street_button, _avenue_button, _save_button, _load_button]:
		button.disabled = not enabled
	if not enabled:
		_cancel_button.disabled = true
	else:
		_cancel_button.disabled = not _can_cancel


func set_road_tool(tool: int, road_class: int) -> void:
	_set_pressed_state(tool, road_class)


func _set_pressed_state(tool: int, road_class: int) -> void:
	_suppress_tool_signals = true
	_straight_button.set_pressed_no_signal(tool == RoadSystem.Tool.STRAIGHT)
	_curve_button.set_pressed_no_signal(tool == RoadSystem.Tool.CURVE)
	_roundabout_button.set_pressed_no_signal(tool == RoadSystem.Tool.ROUNDABOUT)
	_demolish_button.set_pressed_no_signal(tool == RoadSystem.Tool.DEMOLISH)
	_street_button.set_pressed_no_signal(road_class == RoadNetwork.CLASS_STREET)
	_avenue_button.set_pressed_no_signal(road_class == RoadNetwork.CLASS_AVENUE)
	_suppress_tool_signals = false


func set_road_network(stats: Dictionary) -> void:
	var edge_count := int(stats.get("edges", 0))
	var junction_count := int(stats.get("T", 0)) + int(stats.get("cross", 0)) + int(stats.get("multi", 0)) + int(stats.get("roundabouts", 0))
	var length_metres := float(stats.get("length", 0.0))
	var text := "%d ROADS" % edge_count
	if junction_count > 0:
		text += " · %d JUNCTIONS" % junction_count
	_road_stats.text = text
	_road_stats.tooltip_text = "%d m of road · total build cost %s" % [int(round(length_metres)), _format_number(int(stats.get("total_cost", 0)))]
	_avenue_button.tooltip_text = "Avenue: 9 m asphalt, 11.5 m with sidewalks"
	_street_button.tooltip_text = "Street: 6 m asphalt, 8.5 m with sidewalks"


func set_road_placement(info: Dictionary) -> void:
	var mode := String(info.get("mode", "OFF"))
	var stage_text := String(info.get("stage_label", ""))
	if mode == "OFF":
		_stage_label.text = "SELECT A ROAD TOOL"
	else:
		_stage_label.text = stage_text
	var cost := int(info.get("cost", 0))
	var length := float(info.get("length", 0.0))
	_cost_label.text = "COST " + _format_number(cost) if cost > 0 else "COST —"
	_length_label.text = "LENGTH %d m" % int(round(length)) if length > 0.5 else "LENGTH —"
	var valid := bool(info.get("valid", true))
	var reason := String(info.get("reason", ""))
	_can_cancel = bool(info.get("can_cancel", false)) and _roads_enabled
	_cancel_button.disabled = not _can_cancel
	if not valid:
		_valid_label.text = "BLOCKED · " + (reason if reason != "" else "CANNOT BUILD HERE")
		_valid_label.add_theme_color_override("font_color", BLOCKED_COLOR)
	elif mode == "DEMOLISH":
		_valid_label.text = "CLICK TO DEMOLISH"
		_valid_label.add_theme_color_override("font_color", UiTheme.AMBER)
	elif mode == "OFF":
		_valid_label.text = "1–4 SELECT A TOOL"
		_valid_label.add_theme_color_override("font_color", UiTheme.MUTED)
	else:
		_valid_label.text = "READY"
		_valid_label.add_theme_color_override("font_color", UiTheme.ACCENT)


func toast(text: String) -> void:
	_toast_label.text = text
	_toast_panel.visible = true
	_toast_panel.modulate = Color(1, 1, 1, 1)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.4)
	_toast_tween.tween_property(_toast_panel, "modulate:a", 0.0, 0.35)
	_toast_tween.tween_callback(func() -> void: _toast_panel.visible = false)


func _on_tool_toggled(on: bool, tool: int) -> void:
	if _suppress_tool_signals:
		return
	road_tool_selected.emit(tool if on else RoadSystem.Tool.NONE)


func _on_new_map_pressed() -> void:
	new_map_requested.emit()


func _on_menu_pressed() -> void:
	menu_requested.emit()


## The 1280-wide design shrinks a lot in a phone browser. On a narrow window
## the small readouts get their own larger sizes so seed, chunks, zoom and the
## road dock stay legible without moving or hiding working controls.
func _apply_responsive_layout() -> void:
	var window_width := _window_width()
	var compact := window_width < 900
	_title.add_theme_font_size_override("font_size", 28 if compact else 15)
	_tile_label.add_theme_font_size_override("font_size", 20 if compact else 12)
	_seed_label.add_theme_font_size_override("font_size", 22 if compact else 11)
	_hint.add_theme_font_size_override("font_size", 16 if compact else 11)
	_chunk_label.add_theme_font_size_override("font_size", 20 if compact else 11)
	_zoom_label.add_theme_font_size_override("font_size", 20 if compact else 11)
	_seed_label.add_theme_color_override("font_color", UiTheme.MUTED)
	_tile_label.add_theme_color_override("font_color", UiTheme.MUTED)
	_hint.text = "DRAG PAN · PINCH ZOOM · 1–4 ROADS · ESC" if compact else "DRAG / WASD TO PAN  ·  WHEEL / PINCH TO ZOOM  ·  1–4 ROADS  ·  ESC CANCEL"
	_dock.custom_minimum_size.x = 316.0 if compact else 326.0
	_road_stats.add_theme_font_size_override("font_size", 15 if compact else 11)
	_stage_label.add_theme_font_size_override("font_size", 16 if compact else 12)
	_cost_label.add_theme_font_size_override("font_size", 20 if compact else 14)
	_length_label.add_theme_font_size_override("font_size", 20 if compact else 14)
	_valid_label.add_theme_font_size_override("font_size", 15 if compact else 11)
	_dock_hint.add_theme_font_size_override("font_size", 13 if compact else 10)
	for button in [_straight_button, _curve_button, _roundabout_button, _demolish_button]:
		button.add_theme_font_size_override("font_size", 18 if compact else 13)
	for button in [_street_button, _avenue_button, _cancel_button, _save_button, _load_button]:
		button.add_theme_font_size_override("font_size", 16 if compact else 12)
	_toast_label.add_theme_font_size_override("font_size", 20 if compact else 14)
	_toast_panel.offset_left = -300.0 if compact else -240.0
	_toast_panel.offset_right = 300.0 if compact else 240.0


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


func _format_number(value: int) -> String:
	var text := str(absi(value))
	var result := ""
	while text.length() > 3:
		result = "," + text.substr(text.length() - 3) + result
		text = text.substr(0, text.length() - 3)
	return ("-" if value < 0 else "") + text + result
