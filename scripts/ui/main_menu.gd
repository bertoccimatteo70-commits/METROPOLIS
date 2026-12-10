extends Control

@onready var _new_city: Button = %NewCityButton
@onready var _settings_button: Button = %SettingsButton
@onready var _exit_button: Button = %ExitButton
@onready var _version_label: Label = %VersionLabel
@onready var _content: VBoxContainer = %Content
@onready var _title: Label = %Title
@onready var _subtitle: Label = %Subtitle
@onready var _meta: Label = %Meta
@onready var _stats: VBoxContainer = %Stats
@onready var _grid_label: Label = %Grid
@onready var _margin: MarginContainer = %Margin
@onready var _settings_overlay: Control = %SettingsOverlay
@onready var _settings_panel: PanelContainer = %SettingsPanel
@onready var _volume_slider: HSlider = %VolumeSlider
@onready var _volume_value: Label = %VolumeValue
@onready var _fullscreen_toggle: CheckButton = %FullscreenToggle
@onready var _fullscreen_note: Label = %FullscreenNote
@onready var _back_button: Button = %BackButton
var _map_size_spin: SpinBox
var _map_size_value: Label
var _map_size_label: Label


func _ready() -> void:
	theme = UiTheme.build()

	_new_city.pressed.connect(_start_new_city)
	_settings_button.pressed.connect(_open_settings)
	_exit_button.pressed.connect(_quit)
	_back_button.pressed.connect(_close_settings)
	_volume_slider.value_changed.connect(_on_volume_changed)
	_fullscreen_toggle.toggled.connect(Settings.set_fullscreen)
	_setup_map_size_controls()
	_map_size_spin.value_changed.connect(_on_map_size_changed)

	_map_size_spin.value = Settings.map_size
	_volume_slider.value = Settings.master_volume * 100.0
	_volume_value.text = "%d%%" % roundi(_volume_slider.value)
	_fullscreen_toggle.button_pressed = Settings.fullscreen
	_refresh_map_size_labels()

	if OS.has_feature("web"):
		_exit_button.hide()
		_fullscreen_toggle.hide()
		_fullscreen_note.show()
	else:
		_fullscreen_note.hide()

	_version_label.text = "v%s · DAY 2 · PROCEDURAL MAP" % str(ProjectSettings.get_setting("application/config/version", "0.2.1"))
	_apply_responsive_layout()
	get_viewport().size_changed.connect(_apply_responsive_layout)
	_new_city.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _settings_overlay.visible:
		get_viewport().set_input_as_handled()
		_close_settings()


func _start_new_city() -> void:
	SceneRouter.go_to(SceneRouter.CITY_SCENE)


func _open_settings() -> void:
	_settings_overlay.visible = true
	_back_button.grab_focus()


func _close_settings() -> void:
	_settings_overlay.visible = false
	_new_city.grab_focus()


func _quit() -> void:
	get_tree().quit()


func _on_volume_changed(value: float) -> void:
	Settings.set_master_volume(value / 100.0)
	_volume_value.text = "%d%%" % roundi(value)


## Older menu scenes did not ship the map-size row. Build it from the shared
## theme when it is absent, so the saved sizes work without a second scene.
func _setup_map_size_controls() -> void:
	_map_size_label = get_node_or_null("%MapSizeLabel") as Label
	_map_size_spin = get_node_or_null("%MapSizeSpin") as SpinBox
	_map_size_value = get_node_or_null("%MapSizeValue") as Label
	if _map_size_spin != null and _map_size_label != null and _map_size_value != null:
		return

	var row := HBoxContainer.new()
	row.name = "MapRow"
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	_map_size_label = Label.new()
	_map_size_label.name = "MapSizeLabel"
	_map_size_label.text = "MAP SIZE"
	_map_size_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_map_size_label.add_theme_font_size_override("font_size", 12)
	_map_size_label.add_theme_color_override("font_color", UiTheme.MUTED)
	row.add_child(_map_size_label)

	_map_size_spin = SpinBox.new()
	_map_size_spin.name = "MapSizeSpin"
	_map_size_spin.custom_minimum_size = Vector2(112, 40)
	_map_size_spin.min_value = Settings.MIN_MAP_SIZE
	_map_size_spin.max_value = Settings.MAX_MAP_SIZE
	_map_size_spin.step = 1
	_map_size_spin.select_all_on_focus = true
	_map_size_spin.update_on_text_changed = true
	row.add_child(_map_size_spin)

	_map_size_value = Label.new()
	_map_size_value.name = "MapSizeValue"
	_map_size_value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_map_size_value.add_theme_font_size_override("font_size", 12)
	_map_size_value.add_theme_color_override("font_color", UiTheme.MUTED)
	row.add_child(_map_size_value)

	var button_row := _content.get_node_or_null("ButtonRow")
	_content.add_child(row)
	if button_row != null:
		_content.move_child(row, button_row.get_index())


func _on_map_size_changed(value: float) -> void:
	Settings.set_map_size(roundi(value))
	_refresh_map_size_labels()


func _refresh_map_size_labels() -> void:
	var cells := "%d × %d" % [Settings.map_size, Settings.map_size]
	_map_size_value.text = "× %d" % Settings.map_size
	_grid_label.text = "MAP   " + cells
	_map_size_spin.tooltip_text = "Map: %s cells. Larger maps stream chunks as you pan." % cells


func _apply_responsive_layout() -> void:
	var window_width := _window_width()
	var wide := window_width >= 760
	var side := 88 if wide else 28
	_margin.add_theme_constant_override("margin_left", side)
	_margin.add_theme_constant_override("margin_right", side)
	_title.add_theme_font_size_override("font_size", 78 if wide else 46)
	_subtitle.visible = window_width >= 520
	_meta.visible = wide
	_stats.visible = wide
	_content.custom_minimum_size.x = 560.0 if wide else 0.0
	_settings_panel.custom_minimum_size.x = minf(460.0, window_width - 48.0)
	_map_size_spin.custom_minimum_size.x = 112.0 if wide else 96.0
	_map_size_label.add_theme_font_size_override("font_size", 12 if wide else 18)
	_map_size_value.add_theme_font_size_override("font_size", 12 if wide else 18)
	_map_size_spin.get_line_edit().add_theme_font_size_override("font_size", 16 if wide else 20)


func _window_width() -> int:
	if OS.has_feature("web") and Engine.has_singleton("JavaScriptBridge"):
		var bridge = Engine.get_singleton("JavaScriptBridge")
		var value = bridge.eval("window.innerWidth")
		if value != null:
			return int(value)
	var width := DisplayServer.window_get_size().x
	if width <= 0:
		width = int(get_viewport_rect().size.x)
	return width
