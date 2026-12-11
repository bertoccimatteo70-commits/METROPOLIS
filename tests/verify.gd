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
	await _verify_roads(settings)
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


func _verify_roads(settings: Node) -> void:
	settings.map_size = 128
	settings.map_seed = 424242
	var city = load("res://scenes/city.tscn").instantiate()
	root.add_child(city)
	await process_frame
	var terrain = city.get_node("Terrain")
	var roads = city.get_node("Roads")
	var renderer = city.get_node("Roads/RoadRenderer")
	var hud = city.get_node("HUD")
	var guard := 0
	while (terrain.is_generating() or not roads.is_map_ready()) and guard < 900:
		await process_frame
		guard += 1
	_check(roads.is_map_ready(), "road system is ready")

	var spots: Array[Vector2] = []
	var limit := 62
	for z in range(-limit, limit + 1, 3):
		for x in range(-limit, limit + 1, 3):
			var p := Vector2(float(x), float(z))
			if terrain.get_height_at(p.x, p.y) > terrain.water_level + 1.0 and terrain.get_slope_at(p.x, p.y) < 0.12:
				spots.append(p)
	_check(spots.size() > 10, "road test has flat candidates")

	var a := Vector2(2, -43)
	var b := Vector2(-4, -19)
	var first: Dictionary = roads.plan_segment(a, b, a.lerp(b, 0.5), 0, false)
	_check(bool(first.get("valid", false)), "straight road plan is valid")
	if not bool(first.get("valid", false)):
		city.queue_free()
		await process_frame
		return
	a = first["start_point"]
	b = first["end_point"]
	var preview := RoadGeometry.build_preview_edges(first["network"], first["new_edge_ids"], 0.35)
	_check(not preview.is_empty() and preview[0].size() > 0, "placement preview has geometry")
	_check(roads.build_plan(first), "straight road builds")
	roads.update_visibility(terrain.get_loaded_chunk_coords())
	var stats: Dictionary = roads.get_network().network_stats()
	_check(int(stats["edges"]) == 1, "straight road is one edge")
	_check(int(stats["ends"]) == 2, "straight road has two dead ends")
	_check(renderer.get_built_tile_count() > 0 and renderer.get_triangle_count() > 0, "road mesh tiles are built")
	_check(renderer.get_visible_tile_count() > 0, "road mesh tiles are visible")
	print("VERIFY_ROAD straight edges=%d tiles=%d tris=%d" % [int(stats["edges"]), renderer.get_built_tile_count(), renderer.get_triangle_count()])

	# The graded terrain under the ribbon must not cover the asphalt.
	var road_edge: RoadNetwork.EdgeData = roads.get_network().edges[first["new_edge_ids"][0]]
	var middle: Vector2 = a.lerp(b, 0.5)
	var surface_y: float = roads.get_network().edge_height(road_edge, 0.5) + 0.055
	var cx := floori((middle.x + 64.0) / 16.0)
	var cz := floori((middle.y + 64.0) / 16.0)
	var chunk: MeshInstance3D = terrain.get_node_or_null("Chunks/Chunk_%02d_%02d" % [cx, cz])
	_check(chunk != null and chunk.mesh != null, "terrain chunk under the road exists")
	if chunk != null and chunk.mesh != null:
		var arrays := chunk.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var nearest := INF
		var nearest_y := 0.0
		for vertex in vertices:
			var distance := Vector2(vertex.x, vertex.z).distance_to(middle)
			if distance < nearest:
				nearest = distance
				nearest_y = vertex.y
		_check(nearest < 1.5, "terrain mesh vertex near the road")
		_check(nearest_y <= surface_y + 0.25, "graded terrain mesh stays below the road surface")
		print("VERIFY_ROAD_GRADE mesh=%.2f road=%.2f" % [nearest_y, surface_y])

	var tiles: Dictionary = RoadGeometry.build_tiles(roads.get_network(), 16.0, Vector2(-64, -64))
	var geometry_ok := true
	for key in tiles:
		for layer in tiles[key]:
			var surface = tiles[key][layer]
			if surface == null or surface.is_empty():
				continue
			for index in surface.indices:
				if int(index) < 0 or int(index) >= surface.vertices.size():
					geometry_ok = false
	_check(geometry_ok, "road mesh indices are in range")

	var normal := (b - a).normalized().orthogonal()
	var mid: Vector2 = a.lerp(b, 0.5)
	var cross_plan: Dictionary = roads.plan_segment(mid + normal * 16.0, mid - normal * 16.0, mid, 0, false)
	_check(bool(cross_plan.get("valid", false)), "cross road plan is valid")
	if bool(cross_plan.get("valid", false)):
		_check(roads.build_plan(cross_plan), "cross road builds")
		stats = roads.get_network().network_stats()
		_check(int(stats["cross"]) >= 1, "automatic four-way junction is detected")

	var curve_plan := {}
	for i in range(0, spots.size(), 2):
		for j in range(i + 1, spots.size(), 7):
			var c0: Vector2 = spots[i]
			var c1: Vector2 = spots[j]
			if c0.distance_to(c1) < 10.0 or c0.distance_to(c1) > 26.0:
				continue
			var bend: Vector2 = c0.lerp(c1, 0.5) + (c1 - c0).normalized().orthogonal() * 3.5
			var plan: Dictionary = roads.plan_segment(c0, c1, bend, 1, true)
			if bool(plan.get("valid", false)):
				curve_plan = plan
				break
		if not curve_plan.is_empty():
			break
	_check(not curve_plan.is_empty(), "curved road plan is valid")
	if not curve_plan.is_empty():
		_check(roads.build_plan(curve_plan), "curved road builds")
		var curve_edge: RoadNetwork.EdgeData = curve_plan["network"].edges[curve_plan["new_edge_ids"][0]]
		var chord_mid: Vector2 = curve_edge.points[0].lerp(curve_edge.points[curve_edge.points.size() - 1], 0.5)
		_check(curve_edge.control.distance_to(chord_mid) > 1.0, "curve has an off-line control point")

	var round_plan := {}
	for z in range(-26, 27, 3):
		for x in range(-26, 27, 3):
			var plan: Dictionary = roads.plan_roundabout(Vector2(x, z))
			if bool(plan.get("valid", false)):
				round_plan = plan
				break
		if not round_plan.is_empty():
			break
	_check(not round_plan.is_empty(), "roundabout plan is valid")
	if not round_plan.is_empty():
		var center: Vector2 = round_plan["start_point"]
		_check(roads.build_plan(round_plan), "roundabout builds")
		stats = roads.get_network().network_stats()
		_check(int(stats["roundabouts"]) == 1, "roundabout is in the network")
		var approach: Dictionary = roads.plan_segment(center + Vector2(0, 30), center + Vector2(0, 10), center, 0, false)
		_check(bool(approach.get("valid", false)), "roundabout approach is valid")
		if bool(approach.get("valid", false)):
			_check(roads.build_plan(approach), "roundabout approach builds")
			var rnode = roads.get_network().find_roundabout_near(center, 1.0)
			_check(rnode != null and rnode.edges.size() == 1, "roundabout has one connected approach")
			var demo: Dictionary = roads.plan_demolition(center)
			_check(bool(demo.get("valid", false)) and bool(demo.get("roundabout", false)), "roundabout demolition plan is valid")
			if bool(demo.get("valid", false)):
				_check(roads.build_plan(demo), "roundabout demolition builds")
				_check(int(roads.get_network().network_stats()["roundabouts"]) == 0, "roundabout is removed from the network")

	var start_node: RoadNetwork.NodeData = roads.get_network().find_node_near(a, 1.0)
	_check(start_node != null, "straight road start node exists")
	if start_node != null:
		var short_plan: Dictionary = roads.plan_segment(start_node.position, start_node.position + normal * 5.0, start_node.position, 0, false)
		_check(not bool(short_plan.get("valid", false)), "short stub at a junction is rejected")
		_check(String(short_plan.get("reason", "")).contains("TOO SHORT"), "short stub reports its reason")
	var tangent := (b - a).normalized()
	var overlap: Dictionary = roads.plan_segment(a + normal * 2.0 - tangent * 12.0, b + normal * 2.0 + tangent * 12.0, a.lerp(b, 0.5) + normal * 2.0, 0, false)
	_check(not bool(overlap.get("valid", false)), "overlapping road is rejected")
	var water: Dictionary = roads.plan_segment(Vector2(31, 31), Vector2(39, 31), Vector2(35, 31), 0, false)
	_check(not bool(water.get("valid", false)) and String(water.get("reason", "")).contains("WATER"), "water placement is rejected")

	_check(hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/Header/RoadStats").text.contains("ROAD"), "HUD road count is updated")
	var saved_edges: int = roads.get_network().edges.size()
	_check(roads.save_network(), "road network saves")
	_check(FileAccess.file_exists("user://road_network.json"), "road save file exists")
	_check(roads.load_network(), "road network loads")
	_check(roads.get_network().edges.size() == saved_edges, "load restores the road count")
	print("VERIFY_ROAD_NETWORK edges=%d junctions=%d" % [saved_edges, int(roads.get_network().network_stats()["junctions"])])

	roads.set_tool(RoadSystem.Tool.NONE)
	var key := InputEventKey.new()
	key.keycode = KEY_1
	key.pressed = true
	Input.parse_input_event(key)
	await process_frame
	_check(roads.tool == RoadSystem.Tool.STRAIGHT, "keyboard 1 selects the straight tool")
	roads.cancel_placement()
	var mouse := InputEventMouseButton.new()
	mouse.button_index = MOUSE_BUTTON_LEFT
	mouse.pressed = true
	mouse.position = Vector2(640, 360)
	Input.parse_input_event(mouse)
	await process_frame
	_check(roads.stage == RoadSystem.Stage.WAIT_END, "mouse click starts a road")
	roads.cancel_placement()
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.device = 1
	touch.position = Vector2(640, 360)
	touch.pressed = true
	Input.parse_input_event(touch)
	await process_frame
	touch.pressed = false
	Input.parse_input_event(touch)
	await process_frame
	_check(roads.stage == RoadSystem.Stage.WAIT_END, "touch tap starts a road")
	roads.cancel_placement()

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
