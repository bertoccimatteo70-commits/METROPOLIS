extends Node3D
## Fixed isometric camera rig.
## Drag with the mouse or a finger to pan, wheel or pinch to zoom.
## Motion is smoothed toward a target, so the view never snaps.

const START_SIZE := 54.0
const MIN_SIZE := 12.0
const MAX_SIZE := 96.0
const SMOOTH_SPEED := 9.0
const ZOOM_STEP := 1.12

@export var grid_size := 64
@export var pan_bounds := 34.0
@export var keyboard_pan_speed := 24.0

@onready var _camera: Camera3D = $Camera3D

var _target := Vector3.ZERO
var _target_size := START_SIZE
var _current_size := START_SIZE
var _dragging := false
var _drag_distance := 0.0
var _active_touch := -1
var _pinch_distance := 0.0


func _ready() -> void:
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = START_SIZE
	_camera.look_at_from_position(_camera.position, Vector3.ZERO, Vector3.UP)


func _process(delta: float) -> void:
	_keyboard_pan(delta)
	var weight := 1.0 - exp(-SMOOTH_SPEED * delta)
	_camera.size = lerpf(_camera.size, _target_size, weight)
	var desired := _target + Vector3(0.0, _camera.size, _camera.size)
	_camera.global_position = _camera.global_position.lerp(desired, weight)
	_camera.look_at(_target, Vector3.UP)


func _keyboard_pan(delta: float) -> void:
	var move := Vector2.ZERO
	if Input.is_action_pressed("ui_left"):
		move.x -= 1.0
	if Input.is_action_pressed("ui_right"):
		move.x += 1.0
	if Input.is_action_pressed("ui_up"):
		move.y -= 1.0
	if Input.is_action_pressed("ui_down"):
		move.y += 1.0
	if move == Vector2.ZERO:
		return
	move = move.normalized() * keyboard_pan_speed * (_camera.size / START_SIZE) * delta
	_pan_by(Vector2(move.x, move.y), 1.0)


func get_target_position() -> Vector3:
	return _target


func get_zoom_percent() -> float:
	return clampf(START_SIZE / _camera.size * 100.0, 10.0, 400.0)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					_zoom_by(1.0 / ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					_zoom_by(ZOOM_STEP)
			MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE:
				_dragging = button.pressed
				if button.pressed:
					_drag_distance = 0.0

	elif event is InputEventMouseMotion:
		if _dragging:
			var motion := event as InputEventMouseMotion
			_drag_distance += motion.relative.length()
			if _drag_distance > 3.0:
				_pan_by(motion.relative, 1.0)

	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		if touch.pressed and _active_touch == -1:
			_active_touch = touch.index
		elif not touch.pressed and touch.index == _active_touch:
			_active_touch = -1

	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if drag.index == _active_touch:
			_pan_by(drag.relative, 1.0)
		# Pinch: compare against every other finger on the screen.
		for i in 64:
			if i == drag.index:
				continue
			if _touches.has(i):
				var other: Vector2 = _touches[i]
				var span := drag.position.distance_to(other)
				if _pinch_distance > 0.0:
					_zoom_by(clampf(_pinch_distance / span, 0.9, 1.1))
				_pinch_distance = span
				break


func _pan_by(relative: Vector2, factor: float) -> void:
	var right := _camera.global_transform.basis.x
	var forward := Vector3(-right.z, 0.0, right.x).normalized()
	var scale_factor := _camera.size / START_SIZE
	_target += (right * -relative.x + forward * relative.y) * scale_factor * factor
	_target.x = clampf(_target.x, -pan_bounds, pan_bounds)
	_target.z = clampf(_target.z, -pan_bounds, pan_bounds)


func _zoom_by(factor: float) -> void:
	_target_size = clampf(_target_size * factor, MIN_SIZE, MAX_SIZE)
