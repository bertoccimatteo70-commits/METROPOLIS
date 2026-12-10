extends SceneTree
## Headless verification for the Day 1 + Day 2 completion work.
## Run with:
##   godot --headless --path . --script tests/verify.gd
## Exit code 0 means every check passed.

var _failures := 0


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var settings := root.get_node_or_null("Settings")
	_check(settings != null, "Settings autoload exists")
	if settings == null:
		_finish()
		return

	var first := _generate(96, 96, 4242)
	var second := _generate(96, 96, 4242)
	_check(first.heights == second.heights, "same seed reproduces the height field")
	_check(first.build_height_texture().get_width() == 97, "height texture follows the 96 grid")

	var signatures: Array[float] = []
	var lowest_land := 1.0
	var highest_land := 0.0
	var max_step := 0.0
	for map_seed in [11, 22, 33, 44, 55]:
		var generator := _generate(128, 128, map_seed)
		_check(generator.land_ratio > 0.20 and generator.land_ratio < 0.85, "land ratio for seed %d" % map_seed)
		_check(generator.max_height - generator.min_height > 4.0, "altitude range for seed %d" % map_seed)
		lowest_land = minf(lowest_land, generator.land_ratio)
		highest_land = maxf(highest_land, generator.land_ratio)
		signatures.append(_signature(generator))
		max_step = maxf(max_step, _largest_neighbour_step(generator))
		var water_samples := 0
		for height in generator.heights:
			if height <= generator.water_level:
				water_samples += 1
		_check(water_samples > 0, "water for seed %d" % map_seed)
	_check(_unique(signatures), "five seeds give different maps")
	_check(highest_land - lowest_land > 0.02, "land coverage varies between seeds")
	_check(max_step < 4.0, "height steps stay finite and continuous")
	print("VERIFY_SEEDS land=%.1f..%.1f%% max_step=%.2f" % [lowest_land * 100.0, highest_land * 100.0, max_step])

	var odd := _generate(96, 64, 808)
	_check(odd.map_width == 96 and odd.map_height == 64, "non-square map dimensions are kept")
	var odd_texture := odd.build_height_texture()
	_check(odd_texture.get_width() == 97 and odd_texture.get_height() == 65, "non-square height texture")

	await _verify_streaming()
	await _verify_camera()
	await _verify_menu(settings)
	await _verify_city(settings)
	settings.set_map_size(64)
	_finish()


func _generate(width: int, height: int, map_seed: int) -> TerrainGenerator:
	var generator := TerrainGenerator.new()
	generator.configure(width, height, map_seed)
	generator.generate()
	_check(generator.heights.size() == (width + 1) * (height + 1), "grid size %d x %d" % [width, height])
	return generator


func _signature(generator: TerrainGenerator) -> float:
	var signature := 0.0
	for i in 48:
		signature += generator.get_height(float(i) * 1.37 + 3.0, float(i) * 0.91 + 5.0)
	return signature


func _largest_neighbour_step(generator: TerrainGenerator) -> float:
	var largest := 0.0
	var row := generator.map_width + 1
	for z in generator.map_height + 1:
		for x in generator.map_width:
			var a := generator.heights[z * row + x]
			var b := generator.heights[z * row + x + 1]
			largest = maxf(largest, absf(a - b))
	for z in generator.map_height:
		for x in generator.map_width + 1:
			var a := generator.heights[z * row + x]
			var b := generator.heights[(z + 1) * row + x]
			largest = maxf(largest, absf(a - b))
	return largest


func _unique(values: Array[float]) -> bool:
	for i in values.size():
		for j in range(i + 1, values.size()):
			if is_equal_approx(values[i], values[j]):
				return false
	return true


func _verify_streaming() -> void:
	var terrain := CityTerrain.new()
	terrain.map_width = 256
	terrain.map_height = 256
	root.add_child(terrain)
	await process_frame
	var finished := {"value": false}
	terrain.generation_finished.connect(func(_seed: int, _w: int, _h: int) -> void: finished.value = true)
	terrain.generate(9090, Vector3.ZERO, 54.0)
	var guard := 0
	while not finished.value and guard < 900:
		await process_frame
		guard += 1
	_check(finished.value, "256 map generation finished")
	_check(terrain.get_total_chunk_count() == 256, "256 map has 256 chunk slots")
	_check(terrain.get_chunk_count() > 0, "initial chunks are loaded")
	_check(terrain.get_chunk_count() < terrain.get_total_chunk_count(), "distant chunks wait for the camera")
	_check(terrain.is_chunk_loaded(8, 8), "center chunk is loaded at startup")
	var initial_loaded := terrain.get_chunk_count()

	terrain.update_visibility(Vector3(100.0, 0.0, 100.0), 12.0)
	guard = 0
	while guard < 120:
		await process_frame
		guard += 1
	_check(terrain.is_chunk_loaded(14, 14), "far chunk loads after panning")
	_check(not terrain.is_chunk_loaded(8, 8), "old chunk unloads after panning")
	_check(terrain.get_chunk_count() < initial_loaded, "streaming reduces loaded chunks when zoomed in")
	var child_meshes := 0
	for child in terrain.get_node("Chunks").get_children():
		if child is MeshInstance3D:
			child_meshes += 1
	_check(child_meshes == terrain.get_chunk_count(), "chunk nodes match the loaded count")
	print("VERIFY_STREAM initial=%d far=%d total=%d children=%d" % [
		initial_loaded, terrain.get_chunk_count(), terrain.get_total_chunk_count(), child_meshes
	])

	terrain.update_visibility(Vector3.ZERO, 54.0)
	guard = 0
	while guard < 300:
		await process_frame
		guard += 1
	_check(terrain.is_chunk_loaded(8, 8), "center chunk reloads")
	terrain.queue_free()
	await process_frame


func _verify_camera() -> void:
	var rig := IsometricCameraRig.new()
	var camera := Camera3D.new()
	camera.name = "Camera3D"
	rig.add_child(camera)
	root.add_child(rig)
	await process_frame
	_check(camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "camera stays orthographic")
	_check(is_equal_approx(rig.rotation_degrees.x, -35.264) and is_equal_approx(rig.rotation_degrees.y, 45.0), "isometric angles are fixed")

	rig.set_map_size(96, 64)
	rig.pan_screen(Vector2(-100000.0, 0.0))
	_check(absf(rig.get_target_position().x) <= 46.01, "96 map x bound")
	rig.pan_screen(Vector2(0.0, -100000.0))
	_check(absf(rig.get_target_position().z) <= 30.01, "64 map z bound")
	rig.set_map_size(256, 256)
	_check(rig.max_size > 96.0, "large maps unlock a wider zoom")
	rig.zoom_by(1000.0)
	_check(rig.get_size() <= rig.max_size, "zoom clamps at the large-map maximum")
	rig.zoom_by(0.0001)
	_check(rig.get_size() >= rig.min_size, "zoom clamps at the minimum")

	var before := rig.get_target_position()
	var key := InputEventKey.new()
	key.keycode = KEY_D
	key.physical_keycode = KEY_D
	key.pressed = true
	Input.parse_input_event(key)
	await create_timer(0.15).timeout
	var release := InputEventKey.new()
	release.keycode = KEY_D
	release.physical_keycode = KEY_D
	release.pressed = false
	Input.parse_input_event(release)
	_check(rig.get_target_position().distance_to(before) > 0.01, "keyboard pan changes the target")
	print("VERIFY_CAMERA size=%.1f zoom=%.1f bounds=(%.1f, %.1f)" % [
		rig.get_size(), rig.get_zoom_percent(), rig.map_width, rig.map_height
	])
	rig.queue_free()
	await process_frame


func _verify_menu(settings: Node) -> void:
	settings.map_size = 128
	var menu = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	await process_frame
	var spin: SpinBox = menu.get_node("%MapSizeSpin")
	_check(roundi(spin.value) == 128, "menu shows the saved map size")
	spin.value = 96
	await process_frame
	_check(settings.map_size == 96, "menu saves the new map size")
	_check(menu.get_node("%MapSizeValue").text == "× 96", "menu map-size label updates")
	_check(menu.get_node("%Grid").text.contains("96 × 96"), "menu stats update")
	menu.queue_free()
	await process_frame


func _verify_city(settings: Node) -> void:
	settings.map_size = 128
	var city = load("res://scenes/city.tscn").instantiate()
	root.add_child(city)
	await process_frame
	var terrain = city.get_node("Terrain")
	var rig = city.get_node("CameraRig")
	var guard := 0
	while terrain.is_generating() and guard < 900:
		await process_frame
		guard += 1
	_check(not terrain.is_generating(), "city map generation finished")
	_check(terrain.map_width == 128 and terrain.map_height == 128, "city uses the menu map size")
	_check(terrain.get_total_chunk_count() == 64, "128 city has 64 chunk slots")
	_check(city.get_node("Water").visible, "water follows a larger map")
	_check(city.get_node("HUD").get_node("Root/Margin/Stack/Bottom/Pad/Row/ChunkLabel").text.begins_with("CHUNKS "), "HUD exposes chunk streaming")
	_check(city.get_node("HUD").get_node("Root/Margin/Stack/Top/Brand/Pad/Stack/SeedLabel").text.contains("128 × 128"), "HUD shows the map size")
	_check(rig.get_map_size() == Vector2i(128, 128), "camera follows the map size")
	print("VERIFY_CITY loaded=%d/%d chunks" % [terrain.get_chunk_count(), terrain.get_total_chunk_count()])
	city.queue_free()
	await process_frame


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	_failures += 1
	push_error("VERIFY FAILED: " + label)
	print("VERIFY FAILED: ", label)


func _finish() -> void:
	print("VERIFY_RESULT failures=", _failures)
	quit(1 if _failures > 0 else 0)
