class_name IsometricCameraRig
extends Node3D
## Fixed isometric camera rig.
## Pan with mouse drag, touch drag, arrow/WASD keys or trackpad.
## Zoom with the wheel, pinch, +/- keys or trackpad magnify.

@export var map_width := 64
@export var map_height := 64
@export var start_size := 54.0
@export var min_size := 12.0
@export var max_size := 96.0
@export var yaw_degrees := 45.0
@export var pitch_degrees := 35.264
@export var smoothing := 12.0
@export var key_pan_speed := 26.0
@export var zoom_step := 1.12
@export var bounds_margin := 2.0

@onready var camera: Camera3D = $Camera3D

var _goal_position := Vector3.ZERO
var _goal_size := 54.0
var _size := 54.0
var _dragging := false
var _build_mode := false
var _touches: Dictionary = {}
var _pinch_distance := 0.0
var _pinching := false


func _ready() -> void:
	rotation_degrees = Vector3(-pitch_degrees, yaw_degrees, 0.0)
	_goal_size = start_size
	_size = start_size
	_goal_position = position
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = _size
	camera.near = 0.1
	camera.far = 800.0


func _process(delta: float) -> void:
	var axis := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		axis.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		axis.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		axis.y += 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		axis.y -= 1.0
	if axis != Vector2.ZERO:
		var speed := key_pan_speed * (_size / start_size)
		_goal_position += (_screen_right() * axis.x + _screen_forward() * axis.y) * speed * delta
		_clamp_goal()

	var blend := 1.0 - exp(-smoothing * delta)
	position = position.lerp(_goal_position, blend)
	_size = lerpf(_size, _goal_size, blend)
	camera.size = _size


func _input(event: InputEvent) -> void:
	# Touch input is handled before the GUI so a drag is never swallowed by a
	# panel. A tap still reaches the buttons normally.
	if event is InputEventScreenTouch:
		_handle_touch(event)
	elif event is InputEventScreenDrag:
		_handle_drag(event)


func _unhandled_input(event: InputEvent) -> void:
	# Touch also reaches the GUI as an emulated mouse. The camera reads the
	# real touch events in _input, so skip the emulated copies here.
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventMouseButton:
		if _build_mode and event.button_index == MOUSE_BUTTON_LEFT:
			return
		_handle_mouse_button(event)
	elif event is InputEventMouseMotion and _dragging:
		pan_screen(event.relative)
	elif event is InputEventMagnifyGesture:
		zoom_by(1.0 / maxf(event.factor, 0.01))
	elif event is InputEventPanGesture:
		pan_screen(event.delta * 22.0)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_EQUAL, KEY_KP_ADD]:
			zoom_in()
			get_viewport().set_input_as_handled()
		elif event.keycode in [KEY_MINUS, KEY_KP_SUBTRACT]:
			zoom_out()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_HOME:
			reset_view()
			get_viewport().set_input_as_handled()


## Move the camera target by a screen-space delta in pixels.
func pan_screen(screen_delta: Vector2) -> void:
	var viewport_height := float(get_viewport().get_visible_rect().size.y)
	if viewport_height <= 1.0:
		return
	var units_per_pixel := _size / viewport_height
	_goal_position += (-_screen_right() * screen_delta.x + _screen_forward() * screen_delta.y) * units_per_pixel
	_clamp_goal()


## Multiply the orthographic size. Values below 1.0 zoom in.
func zoom_by(scale_factor: float) -> void:
	if scale_factor <= 0.0:
		return
	_goal_size = clampf(_goal_size * scale_factor, min_size, max_size)


func zoom_in() -> void:
	zoom_by(1.0 / zoom_step)


func zoom_out() -> void:
	zoom_by(zoom_step)


func reset_view() -> void:
	_goal_position = Vector3.ZERO
	position = Vector3.ZERO
	_goal_size = _fit_size()
	_size = _goal_size
	camera.size = _size


func set_build_mode(active: bool) -> void:
	_build_mode = active
	if active:
		_dragging = false


func is_build_mode() -> bool:
	return _build_mode


func get_target_position() -> Vector3:
	return _goal_position


func set_map_size(width: int, height: int) -> void:
	map_width = maxi(width, 8)
	map_height = maxi(height, 8)
	var dimension := float(maxi(map_width, map_height))
	max_size = maxf(96.0, dimension * 1.6)
	_goal_size = clampf(_goal_size, min_size, max_size)
	_size = clampf(_size, min_size, max_size)
	if camera != null:
		camera.size = _size
	_clamp_goal()


## Sets a useful starting zoom for the current map without changing angles.
## Small maps keep the original 54-unit view; large maps start wider.
func fit_to_map(immediate := true) -> void:
	var fitted := _fit_size()
	_goal_size = fitted
	if immediate:
		_size = fitted
		if camera != null:
			camera.size = _size


func _fit_size() -> float:
	var dimension := float(maxi(map_width, map_height))
	var fitted := start_size * pow(dimension / 64.0, 0.6)
	return clampf(fitted, start_size, minf(180.0, max_size))


func get_map_size() -> Vector2i:
	return Vector2i(map_width, map_height)


func get_size() -> float:
	return _size


func get_zoom_percent() -> float:
	return (start_size / _size) * 100.0


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		zoom_in()
	elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		zoom_out()
	elif event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT]:
		_dragging = event.pressed
		if _dragging:
			Input.set_default_cursor_shape(Input.CURSOR_DRAG)
		else:
			Input.set_default_cursor_shape(Input.CURSOR_ARROW)


func _handle_touch(event: InputEventScreenTouch) -> void:
	if event.pressed:
		_touches[event.index] = event.position
	else:
		_touches.erase(event.index)
	_refresh_pinch()


func _handle_drag(event: InputEventScreenDrag) -> void:
	_touches[event.index] = event.position
	if _touches.size() >= 2:
		var distance := _touch_distance()
		if _pinching and distance > 4.0 and _pinch_distance > 4.0:
			zoom_by(_pinch_distance / distance)
		_pinch_distance = distance
		_pinching = true
	elif _touches.size() == 1 and not _pinching:
		# In build mode one finger aims the road preview and taps to confirm.
		# Two-finger pinch still zooms, and WASD/right-drag still pan.
		if not _build_mode:
			pan_screen(event.relative)


func _refresh_pinch() -> void:
	if _touches.size() >= 2:
		_pinch_distance = _touch_distance()
		_pinching = true
	else:
		_pinching = false
		_pinch_distance = 0.0


func _touch_distance() -> float:
	var keys := _touches.keys()
	if keys.size() < 2:
		return 0.0
	return (_touches[keys[0]] as Vector2).distance_to(_touches[keys[1]])


func _screen_right() -> Vector3:
	var b := camera.global_transform.basis
	return Vector3(b.x.x, 0.0, b.x.z).normalized()


func _screen_forward() -> Vector3:
	var b := camera.global_transform.basis
	return Vector3(-b.z.x, 0.0, -b.z.z).normalized()


func _clamp_goal() -> void:
	var limit_x := float(map_width) * 0.5 - bounds_margin
	var limit_z := float(map_height) * 0.5 - bounds_margin
	_goal_position.x = clampf(_goal_position.x, -limit_x, limit_x)
	_goal_position.z = clampf(_goal_position.z, -limit_z, limit_z)
	_goal_position.y = 0.0
