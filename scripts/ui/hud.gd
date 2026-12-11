class_name CityHud
extends CanvasLayer
## Map readout and the construction dock. The dock has two tabs: roads and
## buildings. It reports player intent; the city owns both systems.

signal menu_requested
signal new_map_requested
signal road_tool_selected(tool: int)
signal road_class_selected(road_class: int)
signal road_cancel_requested
signal road_save_requested
signal road_load_requested
signal building_category_selected(category: int)
signal building_type_selected(type_id: String)
signal building_tool_selected(tool: int)
signal building_rotate_requested
signal building_demolish_requested

const TAB_ROADS := 0
const TAB_BUILDINGS := 1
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
@onready var _margin: MarginContainer = $Root/Margin
@onready var _top_bar: Control = $Root/Margin/Stack/Top
@onready var _bottom_bar: Control = $Root/Margin/Stack/Bottom
@onready var _dock_title: Label = $Root/Margin/Stack/Workspace/Dock/Pad/Stack/Header/Title
@onready var _class_label: Label = $Root/Margin/Stack/Workspace/Dock/Pad/Stack/RoadContent/ClassRow/ClassLabel
@onready var _road_stats: Label = %RoadStats
@onready var _building_stats: Label = %BuildingStats
@onready var _roads_tab: Button = %RoadsTab
@onready var _buildings_tab: Button = %BuildingsTab
@onready var _road_content: VBoxContainer = %RoadContent
@onready var _building_content: VBoxContainer = %BuildingContent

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

@onready var _res_button: Button = %ResButton
@onready var _com_button: Button = %ComButton
@onready var _ind_button: Button = %IndButton
@onready var _pub_button: Button = %PubButton
@onready var _building_list: VBoxContainer = %BuildingList
@onready var _rotate_button: Button = %RotateButton
@onready var _select_button: Button = %SelectButton
@onready var _demolish_building_button: Button = %DemolishBuildingButton
@onready var _building_stage: Label = %BuildingStage
@onready var _building_cost: Label = %BuildingCost
@onready var _building_size: Label = %BuildingSize
@onready var _building_valid: Label = %BuildingValid
@onready var _building_access: Label = %BuildingAccess
@onready var _building_cancel: Button = %BuildingCancelButton
@onready var _building_hint: Label = %BuildingHint

var _rig: IsometricCameraRig
var _generating := false
var _roads_enabled := false
var _buildings_enabled := false
var _can_cancel := false
var _building_can_cancel := false
var _suppress_tool_signals := false
var _suppress_building_signals := false
var _toast_tween: Tween
var _nav_theme: Theme
var _ui_scale := 1.0

var _definitions: Array = []
var _current_category := 0
var _selected_type := "cottage"
var _building_tool := BuildingSystem.Tool.NONE
var _selected_building := false
var _type_buttons: Dictionary = {}
var _type_group: ButtonGroup


func _ready() -> void:
	_nav_theme = UiTheme.build()
	$Root.theme = _nav_theme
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
	_roads_tab.pressed.connect(func() -> void: set_tab(TAB_ROADS))
	_buildings_tab.pressed.connect(func() -> void: set_tab(TAB_BUILDINGS))
	_rotate_button.pressed.connect(func() -> void: building_rotate_requested.emit())
	_select_button.toggled.connect(func(on: bool) -> void:
		if on and not _suppress_building_signals:
			building_tool_selected.emit(BuildingSystem.Tool.SELECT)
		elif not on and not _suppress_building_signals:
			building_tool_selected.emit(BuildingSystem.Tool.NONE)
	)
	_demolish_building_button.pressed.connect(func() -> void: building_demolish_requested.emit())
	_building_cancel.pressed.connect(func() -> void: building_tool_selected.emit(BuildingSystem.Tool.NONE))
	_res_button.pressed.connect(func() -> void: _on_category_pressed(0))
	_com_button.pressed.connect(func() -> void: _on_category_pressed(1))
	_ind_button.pressed.connect(func() -> void: _on_category_pressed(2))
	_pub_button.pressed.connect(func() -> void: _on_category_pressed(3))
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_apply_responsive_layout()
	_set_pressed_state(RoadSystem.Tool.NONE, RoadNetwork.CLASS_STREET)
	set_roads_enabled(false)
	set_buildings_enabled(false)
	set_tab(TAB_ROADS)
	set_process(false)


func bind(rig: Node3D) -> void:
	_rig = rig
	set_process(true)
	_refresh()


## Called once by the city. Builds the category lists from the same catalog
## the placement system uses.
func bind_buildings(definitions: Array) -> void:
	_definitions = definitions
	_current_category = 0
	_selected_type = "cottage"
	_populate_building_list(_current_category)
	_select_category_button(_current_category)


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
	set_buildings_enabled(not active)
	_save_button.disabled = active
	_load_button.disabled = active
	if active:
		_seed_label.text = "GENERATING 0%"
		_stage_label.text = "GENERATING MAP…"
		_cost_label.text = "COST —"
		_length_label.text = "LENGTH —"
		_valid_label.text = "WAIT"
		_valid_label.add_theme_color_override("font_color", UiTheme.MUTED)
		_cancel_button.disabled = true
		_building_stage.text = "GENERATING MAP…"
		_building_cost.text = "COST —"
		_building_size.text = "SIZE —"
		_building_valid.text = "WAIT"
		_building_valid.add_theme_color_override("font_color", UiTheme.MUTED)
		_building_access.text = "ROAD ACCESS —"
		_building_cancel.disabled = true


func set_generation_progress(percent: int) -> void:
	if _generating:
		_seed_label.text = "GENERATING %d%%" % percent


func set_chunk_info(loaded: int, total: int) -> void:
	_chunk_label.text = "CHUNKS %d/%d" % [loaded, total]


func set_tab(tab: int) -> void:
	var road_tab := tab == TAB_ROADS
	_suppress_building_signals = true
	_roads_tab.set_pressed_no_signal(road_tab)
	_buildings_tab.set_pressed_no_signal(not road_tab)
	_suppress_building_signals = false
	_road_stats.visible = road_tab
	_building_stats.visible = not road_tab
	_road_content.visible = road_tab
	_building_content.visible = not road_tab
	_dock_title.text = "ROADWORKS" if road_tab else "BUILDINGS"


func set_roads_enabled(enabled: bool) -> void:
	_roads_enabled = enabled
	for button in [_straight_button, _curve_button, _roundabout_button, _demolish_button, _street_button, _avenue_button]:
		button.disabled = not enabled
	if not enabled:
		_cancel_button.disabled = true
	else:
		_cancel_button.disabled = not _can_cancel


func set_buildings_enabled(enabled: bool) -> void:
	_buildings_enabled = enabled
	_rotate_button.disabled = not enabled
	_select_button.disabled = not enabled
	_demolish_building_button.disabled = not enabled or not _selected_building
	_building_cancel.disabled = not enabled or not _building_can_cancel
	for definition in _definitions:
		var button: Button = _type_buttons.get(String(definition["id"]))
		if button != null:
			button.disabled = not enabled
	for button in [_res_button, _com_button, _ind_button, _pub_button]:
		button.disabled = not enabled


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
	var text := "%d ROAD%s" % [edge_count, "" if edge_count == 1 else "S"]
	if junction_count > 0:
		text += " · %d JUNCTIONS" % junction_count
	_road_stats.text = text
	_road_stats.tooltip_text = "%d m of road · total build cost %s" % [int(round(length_metres)), _format_number(int(stats.get("total_cost", 0)))]
	_avenue_button.tooltip_text = "Avenue: 9 m asphalt, 11.5 m with sidewalks"
	_street_button.tooltip_text = "Street: 6 m asphalt, 8.5 m with sidewalks"


func set_road_placement(info: Dictionary) -> void:
	var mode := String(info.get("mode", "OFF"))
	var stage_text := String(info.get("stage_label", ""))
	_stage_label.text = "SELECT A ROAD TOOL" if mode == "OFF" else stage_text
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


func set_building_tool(tool: int, type_id: String) -> void:
	_building_tool = tool
	_selected_type = type_id
	var definition := BuildingCatalog.get_definition(type_id)
	if not definition.is_empty():
		var category := int(definition["category"])
		if category != _current_category:
			_current_category = category
			_populate_building_list(category)
		_select_category_button(category)
	_suppress_building_signals = true
	_select_button.set_pressed_no_signal(tool == BuildingSystem.Tool.SELECT)
	_suppress_building_signals = false
	_building_can_cancel = tool != BuildingSystem.Tool.NONE
	_building_cancel.disabled = not _buildings_enabled or not _building_can_cancel
	_demolish_building_button.disabled = not _buildings_enabled or not _selected_building
	for id in _type_buttons:
		var button: Button = _type_buttons[id]
		button.set_pressed_no_signal(id == type_id)


func set_building_placement(info: Dictionary) -> void:
	var tool := int(info.get("tool", BuildingSystem.Tool.NONE))
	var name := String(info.get("name", ""))
	var hover_name := String(info.get("hover_name", ""))
	var stage_text := String(info.get("stage_label", ""))
	if tool == BuildingSystem.Tool.NONE:
		_building_stage.text = "SELECT A BUILDING TYPE"
	else:
		_building_stage.text = stage_text
	var cost := int(info.get("cost", 0))
	var width := float(info.get("width", 0.0))
	var depth := float(info.get("depth", 0.0))
	_building_cost.text = "COST " + _format_number(cost) if cost > 0 else "COST —"
	_building_size.text = "SIZE %d×%d" % [int(round(width)), int(round(depth))] if width > 0.0 else "SIZE —"
	var valid := bool(info.get("valid", true))
	var reason := String(info.get("reason", ""))
	_building_can_cancel = bool(info.get("can_cancel", false)) and _buildings_enabled
	_building_cancel.disabled = not _building_can_cancel
	var label := name if name != "" else "BUILDING"
	if hover_name != "":
		label = hover_name
	if not valid:
		_building_valid.text = "BLOCKED · " + (reason if reason != "" else "CANNOT BUILD HERE")
		_building_valid.add_theme_color_override("font_color", BLOCKED_COLOR)
	elif tool == BuildingSystem.Tool.DEMOLISH:
		_building_valid.text = "CLICK TO DEMOLISH"
		_building_valid.add_theme_color_override("font_color", UiTheme.AMBER)
	elif tool == BuildingSystem.Tool.SELECT:
		_building_valid.text = "CLICK TO SELECT"
		_building_valid.add_theme_color_override("font_color", UiTheme.AMBER)
	elif tool == BuildingSystem.Tool.NONE:
		_building_valid.text = "B OR PICK A TYPE"
		_building_valid.add_theme_color_override("font_color", UiTheme.MUTED)
	else:
		_building_valid.text = label.to_upper() + " · READY"
		_building_valid.add_theme_color_override("font_color", UiTheme.ACCENT)
	var access := bool(info.get("access", false))
	var distance := float(info.get("access_distance", 0.0))
	if access:
		_building_access.text = "ROAD ACCESS %d m" % int(round(distance))
		_building_access.add_theme_color_override("font_color", UiTheme.ACCENT)
	elif tool == BuildingSystem.Tool.NONE:
		_building_access.text = "ROAD ACCESS —"
		_building_access.add_theme_color_override("font_color", UiTheme.MUTED)
	else:
		_building_access.text = "NO ROAD ACCESS"
		_building_access.add_theme_color_override("font_color", UiTheme.AMBER)


func set_building_network(stats: Dictionary) -> void:
	var count := int(stats.get("count", 0))
	var no_access := int(stats.get("no_access", 0))
	var text := "%d BUILDING%s" % [count, "" if count == 1 else "S"]
	if no_access > 0:
		text += " · %d NO ACCESS" % no_access
	_building_stats.text = text
	_building_stats.tooltip_text = "%d residential · %d commercial · %d industrial · %d public · value %s" % [
		int(stats.get("residential", 0)), int(stats.get("commercial", 0)),
		int(stats.get("industrial", 0)), int(stats.get("public", 0)),
		_format_number(int(stats.get("cost", 0))),
	]


func set_building_selection(info: Dictionary) -> void:
	_selected_building = bool(info.get("selected", false))
	_demolish_building_button.disabled = not _buildings_enabled or not _selected_building
	if _selected_building:
		var access := bool(info.get("access", false))
		_building_stage.text = "SELECTED · " + String(info.get("name", "BUILDING")).to_upper()
		_building_cost.text = "COST " + _format_number(int(info.get("cost", 0)))
		_building_size.text = "SIZE %d×%d" % [int(round(float(info.get("width", 0.0)))), int(round(float(info.get("depth", 0.0))))]
		_building_valid.text = "ACCESS OK" if access else "NO ROAD ACCESS"
		_building_valid.add_theme_color_override("font_color", UiTheme.ACCENT if access else BLOCKED_COLOR)
		_building_access.text = "ROAD ACCESS %d m · ROTATION %d°" % [int(round(float(info.get("access_distance", 0.0)))), int(info.get("rotation", 0))] if access else "ROTATION %d° · NO ROAD ACCESS" % int(info.get("rotation", 0))
		_building_access.add_theme_color_override("font_color", UiTheme.ACCENT if access else UiTheme.AMBER)
	elif _building_tool == BuildingSystem.Tool.NONE:
		_building_stage.text = "SELECT A BUILDING TYPE"
		_building_cost.text = "COST —"
		_building_size.text = "SIZE —"
		_building_valid.text = "B OR PICK A TYPE"
		_building_valid.add_theme_color_override("font_color", UiTheme.MUTED)
		_building_access.text = "ROAD ACCESS —"
		_building_access.add_theme_color_override("font_color", UiTheme.MUTED)


## True when a screen point is over the construction dock or another HUD bar.
## Touch input reaches the game before the GUI, so placement must ignore taps
## that start on the interface.
func is_screen_over_ui(point: Vector2) -> bool:
	if _dock.get_global_rect().has_point(point):
		return true
	if _top_bar.get_global_rect().has_point(point):
		return true
	if _bottom_bar.get_global_rect().has_point(point):
		return true
	if _toast_panel.visible and _toast_panel.get_global_rect().has_point(point):
		return true
	return false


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


func _populate_building_list(category: int) -> void:
	for child in _building_list.get_children():
		_building_list.remove_child(child)
		child.queue_free()
	_type_buttons.clear()
	_type_group = ButtonGroup.new()
	var definitions := BuildingCatalog.for_category(category)
	var selected_in_category := false
	for definition in definitions:
		if String(definition["id"]) == _selected_type:
			selected_in_category = true
	if not selected_in_category and not definitions.is_empty():
		_selected_type = String(definitions[0]["id"])
	for definition in definitions:
		var button := Button.new()
		button.toggle_mode = true
		button.button_group = _type_group
		button.custom_minimum_size = Vector2(0, roundf(30.0 * _ui_scale))
		button.add_theme_font_size_override("font_size", roundi(12.0 * _ui_scale))
		button.text = "%s · %s" % [String(definition["name"]), _format_number(int(definition["cost"]))]
		var type_id := String(definition["id"])
		button.set_meta("type_id", type_id)
		button.pressed.connect(_on_building_type_button.bind(type_id))
		button.set_pressed_no_signal(type_id == _selected_type)
		_building_list.add_child(button)
		_type_buttons[type_id] = button
	set_buildings_enabled(_buildings_enabled)


func _select_category_button(category: int) -> void:
	_suppress_building_signals = true
	_res_button.set_pressed_no_signal(category == 0)
	_com_button.set_pressed_no_signal(category == 1)
	_ind_button.set_pressed_no_signal(category == 2)
	_pub_button.set_pressed_no_signal(category == 3)
	_suppress_building_signals = false


func _on_category_pressed(category: int) -> void:
	if _suppress_building_signals:
		return
	_current_category = category
	_select_category_button(category)
	var first := BuildingCatalog.first_for_category(category)
	if not first.is_empty():
		_selected_type = String(first["id"])
	_populate_building_list(category)
	building_category_selected.emit(category)


func _on_building_type_button(type_id: String) -> void:
	if _suppress_building_signals:
		return
	_selected_type = type_id
	building_type_selected.emit(type_id)


func _on_tool_toggled(on: bool, tool: int) -> void:
	if _suppress_tool_signals:
		return
	road_tool_selected.emit(tool if on else RoadSystem.Tool.NONE)


func _on_new_map_pressed() -> void:
	new_map_requested.emit()


func _on_menu_pressed() -> void:
	menu_requested.emit()


func _apply_responsive_layout() -> void:
	var window_width := _window_width()
	var window_height := _window_height()
	var compact := window_width < 900
	# The 1280-wide design canvas is scaled down on phones. Grow the HUD in
	# design units by the same ratio so its physical size stays readable.
	# Landscape phones have little height, so cap the growth to keep the dock
	# and the common save/load row on screen.
	var max_scale := 1.6 if window_width > window_height else 3.4
	var ui_scale := clampf(1280.0 / maxf(float(window_width), 1.0), 1.0, max_scale)
	_ui_scale = ui_scale
	var base_font := func(size: int) -> int: return roundi(float(size) * ui_scale)
	_title.add_theme_font_size_override("font_size", base_font.call(15))
	_dock_title.add_theme_font_size_override("font_size", base_font.call(13))
	_tile_label.add_theme_font_size_override("font_size", base_font.call(12))
	_seed_label.add_theme_font_size_override("font_size", base_font.call(11))
	_hint.add_theme_font_size_override("font_size", base_font.call(11))
	_chunk_label.add_theme_font_size_override("font_size", base_font.call(11))
	_zoom_label.add_theme_font_size_override("font_size", base_font.call(11))
	_seed_label.add_theme_color_override("font_color", UiTheme.MUTED)
	_tile_label.add_theme_color_override("font_color", UiTheme.MUTED)
	var short_screen := get_viewport().get_visible_rect().size.y < 760.0
	_building_hint.visible = not short_screen
	_dock_hint.visible = not short_screen
	_hint.text = "PAN · PINCH ZOOM · ESC" if window_width < 520 else ("DRAG PAN · PINCH ZOOM · 1–4 ROADS · B BUILDING · R ROTATE · ESC" if compact else "DRAG / WASD TO PAN  ·  WHEEL / PINCH TO ZOOM  ·  1–4 ROADS · B BUILDINGS · R ROTATE  ·  ESC CANCEL")
	_chunk_label.visible = window_width >= 520
	_class_label.visible = window_width >= 520
	_dock_hint.text = "Tap a start, then an endpoint. Curve: tap the end, move to bend, tap to build." if compact else "Click a start, then an endpoint. Curve: click the end, move to bend, click to build. Right-drag still pans."
	_building_hint.text = "Tap the ground to build. R rotate · X select · Del demolish." if compact else "Pick a type, click the ground. B place · R rotate · X select · Del demolish. The entrance must face a road."
	_new_map_button.add_theme_font_size_override("font_size", base_font.call(12))
	_menu_button.add_theme_font_size_override("font_size", base_font.call(12))
	_new_map_button.custom_minimum_size = Vector2(108.0 * ui_scale, 40.0 * ui_scale)
	_menu_button.custom_minimum_size = Vector2(96.0 * ui_scale, 40.0 * ui_scale)
	_dock.custom_minimum_size.x = minf(340.0 * ui_scale, 790.0)
	var side_margin := roundi(24.0 * ui_scale)
	var vertical_margin := roundi(18.0 * ui_scale)
	_margin.add_theme_constant_override("margin_left", side_margin)
	_margin.add_theme_constant_override("margin_right", side_margin)
	_margin.add_theme_constant_override("margin_top", vertical_margin)
	_margin.add_theme_constant_override("margin_bottom", vertical_margin)
	_road_stats.add_theme_font_size_override("font_size", base_font.call(11))
	_building_stats.add_theme_font_size_override("font_size", base_font.call(11))
	_stage_label.add_theme_font_size_override("font_size", base_font.call(12))
	_cost_label.add_theme_font_size_override("font_size", base_font.call(14))
	_length_label.add_theme_font_size_override("font_size", base_font.call(14))
	_valid_label.add_theme_font_size_override("font_size", base_font.call(11))
	_dock_hint.add_theme_font_size_override("font_size", base_font.call(10))
	for button in [_straight_button, _curve_button, _roundabout_button, _demolish_button]:
		button.add_theme_font_size_override("font_size", base_font.call(13))
		button.custom_minimum_size.y = roundf(34.0 * ui_scale)
	for button in [_street_button, _avenue_button, _cancel_button, _save_button, _load_button]:
		button.add_theme_font_size_override("font_size", base_font.call(12))
		button.custom_minimum_size.y = roundf(30.0 * ui_scale)
	_roads_tab.add_theme_font_size_override("font_size", base_font.call(11))
	_buildings_tab.add_theme_font_size_override("font_size", base_font.call(11))
	_roads_tab.custom_minimum_size.y = roundf(26.0 * ui_scale)
	_buildings_tab.custom_minimum_size.y = roundf(26.0 * ui_scale)
	_building_stage.add_theme_font_size_override("font_size", base_font.call(12))
	_building_cost.add_theme_font_size_override("font_size", base_font.call(14))
	_building_size.add_theme_font_size_override("font_size", base_font.call(14))
	_building_valid.add_theme_font_size_override("font_size", base_font.call(11))
	_building_access.add_theme_font_size_override("font_size", base_font.call(10))
	_building_hint.add_theme_font_size_override("font_size", base_font.call(10))
	for button in [_res_button, _com_button, _ind_button, _pub_button]:
		button.add_theme_font_size_override("font_size", base_font.call(10))
		button.custom_minimum_size.y = roundf(26.0 * ui_scale)
	for button in [_rotate_button, _select_button, _demolish_building_button, _building_cancel, _cancel_button]:
		button.add_theme_font_size_override("font_size", base_font.call(11))
		button.custom_minimum_size.y = roundf((28.0 if short_screen else 30.0) * ui_scale)
	for type_id in _type_buttons:
		var button: Button = _type_buttons[type_id]
		button.add_theme_font_size_override("font_size", base_font.call(12))
		button.custom_minimum_size.y = roundf((27.0 if short_screen else 30.0) * ui_scale)
	_toast_label.add_theme_font_size_override("font_size", base_font.call(14))
	_toast_panel.offset_left = -240.0 * ui_scale
	_toast_panel.offset_right = 240.0 * ui_scale
	_toast_panel.offset_top = -118.0 * ui_scale
	_toast_panel.offset_bottom = -74.0 * ui_scale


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


func _window_height() -> int:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var bridge = Engine.get_singleton("JavaScriptBridge")
		var value = bridge.eval("window.innerHeight")
		if value != null:
			return int(value)
	var height := DisplayServer.window_get_size().y
	if height <= 0:
		height = int(get_viewport().get_visible_rect().size.y)
	return height


func _format_number(value: int) -> String:
	var text := str(absi(value))
	var result := ""
	while text.length() > 3:
		result = "," + text.substr(text.length() - 3) + result
		text = text.substr(0, text.length() - 3)
	return ("-" if value < 0 else "") + text + result
