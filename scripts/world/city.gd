extends Node3D
## City view. Owns the transition back to the main menu on Escape.

const SUN_ROTATION_DEGREES := Vector3(-52.0, -35.0, 0.0)


func _ready() -> void:
	$Sun.rotation_degrees = SUN_ROTATION_DEGREES
	$HUD.bind($CameraRig)
	$HUD.menu_requested.connect(_return_to_menu)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_return_to_menu()


func _return_to_menu() -> void:
	SceneRouter.go_to(SceneRouter.MENU_SCENE)
