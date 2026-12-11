extends Node3D
## City view. Generates a map, refreshes the props and water, and owns the road
## system. Escape first cancels a road tool, then returns to the menu.

const SUN_ROTATION_DEGREES := Vector3(-52.0, -35.0, 0.0)
const FILL_ROTATION_DEGREES := Vector3(-24.0, 145.0, 0.0)

@onready var _terrain: CityTerrain = $Terrain
@onready var _water: WaterSurface = $Water
@onready var _props: CityProps = $Props
@onready var _camera: IsometricCameraRig = $CameraRig
@onready var _roads: RoadSystem = $Roads
@onready var _hud: CityHud = $HUD
@onready var _fill: DirectionalLight3D = $Fill

var _visibility_clock := 0.0
var _map_seed := 0


func _ready() -> void:
	$Sun.rotation_degrees = SUN_ROTATION_DEGREES
	_fill.rotation_degrees = FILL_ROTATION_DEGREES
	var map_size := clampi(Settings.map_size, Settings.MIN_MAP_SIZE, Settings.MAX_MAP_SIZE)
	_terrain.map_width = map_size
	_terrain.map_height = map_size
	_camera.set_map_size(map_size, map_size)
	_camera.fit_to_map(true)
	_hud.bind(_camera)
	_hud.menu_requested.connect(_return_to_menu)
	_hud.new_map_requested.connect(_on_new_map_requested)
	_hud.road_tool_selected.connect(_roads.set_tool)
	_hud.road_class_selected.connect(_roads.set_road_class)
	_hud.road_cancel_requested.connect(_on_road_cancel_requested)
	_hud.road_save_requested.connect(_roads.save_network)
	_hud.road_load_requested.connect(_roads.load_network)
	_terrain.generation_started.connect(_on_generation_started)
	_terrain.generation_progress.connect(_hud.set_generation_progress)
	_terrain.generation_finished.connect(_on_generation_finished)
	_roads.setup(_terrain, _camera, _props)
	_roads.placement_changed.connect(_hud.set_road_placement)
	_roads.network_changed.connect(_hud.set_road_network)
	_roads.tool_changed.connect(_hud.set_road_tool)
	_roads.toast_requested.connect(_hud.toast)
	_roads.terrain_reshaped.connect(_on_terrain_reshaped)
	_roads.map_reload_requested.connect(_on_map_reload_requested)
	_hud.set_road_network({"edges": 0, "length": 0.0})
	_map_seed = Settings.map_seed
	if _map_seed <= 0:
		_map_seed = randi_range(1, 999999)
		Settings.set_map_seed(_map_seed)
	_generate_new_map(_map_seed)


func _process(delta: float) -> void:
	_visibility_clock += delta
	if _visibility_clock < 0.2:
		return
	_visibility_clock = 0.0
	_terrain.update_visibility(_camera.get_target_position(), _camera.get_size())
	_hud.set_chunk_info(_terrain.get_chunk_count(), _terrain.get_total_chunk_count())
	_roads.update_visibility(_terrain.get_loaded_chunk_coords())


func _generate_new_map(seed_value: int) -> void:
	if _terrain.is_generating():
		return
	if seed_value <= 0:
		seed_value = randi_range(1, 999999)
	_map_seed = seed_value
	Settings.set_map_seed(seed_value)
	_terrain.generate(seed_value, _camera.get_target_position(), _camera.get_size())


func _on_new_map_requested() -> void:
	if _terrain.is_generating():
		return
	_roads.clear_pending_load()
	_generate_new_map(randi_range(1, 999999))


func _on_road_cancel_requested() -> void:
	_roads.handle_escape()


func _on_generation_started(_seed_value: int) -> void:
	_roads.on_generation_started()
	_hud.set_generating(true)


func _on_generation_finished(seed_value: int, width: int, height: int) -> void:
	_camera.set_map_size(width, height)
	_water.configure(width, height, _terrain.water_level, _terrain.get_heightmap_texture())
	_props.rebuild(seed_value, _terrain)
	_roads.on_map_ready(seed_value, width, height)
	_terrain.update_visibility(_camera.get_target_position(), _camera.get_size())
	_hud.set_generating(false)
	_hud.set_map_info(seed_value, width, height)
	_hud.set_chunk_info(_terrain.get_chunk_count(), _terrain.get_total_chunk_count())


func _on_terrain_reshaped() -> void:
	_water.set_height_texture(_terrain.get_heightmap_texture())


func _on_map_reload_requested(seed_value: int, map_size: int) -> void:
	if _terrain.is_generating():
		_hud.toast("THE MAP IS STILL GENERATING")
		return
	var size := clampi(map_size, Settings.MIN_MAP_SIZE, Settings.MAX_MAP_SIZE)
	Settings.set_map_size(size)
	_terrain.map_width = size
	_terrain.map_height = size
	_camera.set_map_size(size, size)
	_camera.fit_to_map(true)
	_generate_new_map(seed_value)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _roads.handle_escape():
			get_viewport().set_input_as_handled()
			return
		get_viewport().set_input_as_handled()
		_return_to_menu()


func _return_to_menu() -> void:
	SceneRouter.go_to(SceneRouter.MENU_SCENE)
