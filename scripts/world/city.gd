extends Node3D
## City view. Generates a map, refreshes the props and water, and returns to
## the main menu on Escape without changing the main menu itself.

const SUN_ROTATION_DEGREES := Vector3(-52.0, -35.0, 0.0)

@onready var _terrain: CityTerrain = $Terrain
@onready var _water: WaterSurface = $Water
@onready var _props: CityProps = $Props
@onready var _camera: IsometricCameraRig = $CameraRig
@onready var _hud: CityHud = $HUD

var _visibility_clock := 0.0


func _ready() -> void:
	$Sun.rotation_degrees = SUN_ROTATION_DEGREES
	_hud.bind(_camera)
	_hud.menu_requested.connect(_return_to_menu)
	_hud.new_map_requested.connect(_generate_new_map)
	_terrain.generation_started.connect(_on_generation_started)
	_terrain.generation_progress.connect(_hud.set_generation_progress)
	_terrain.generation_finished.connect(_on_generation_finished)
	_camera.set_map_size(_terrain.map_width, _terrain.map_height)
	_generate_new_map()


func _process(delta: float) -> void:
	_visibility_clock += delta
	if _visibility_clock < 0.25:
		return
	_visibility_clock = 0.0
	_terrain.update_visibility(_camera.get_target_position(), _camera.get_size())


func _generate_new_map() -> void:
	if _terrain.is_generating():
		return
	_terrain.generate(randi_range(1, 999999))


func _on_generation_started(_seed_value: int) -> void:
	_hud.set_generating(true)


func _on_generation_finished(seed_value: int, width: int, height: int) -> void:
	_camera.set_map_size(width, height)
	_water.configure(width, height, _terrain.water_level, _terrain.get_heightmap_texture())
	_props.rebuild(seed_value, _terrain)
	_terrain.update_visibility(_camera.get_target_position(), _camera.get_size())
	_hud.set_generating(false)
	_hud.set_map_info(seed_value, width, height)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_return_to_menu()


func _return_to_menu() -> void:
	SceneRouter.go_to(SceneRouter.MENU_SCENE)
