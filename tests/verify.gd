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
	await _verify_buildings(settings)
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


func _verify_buildings(settings: Node) -> void:
	settings.map_size = 96
	settings.map_seed = 424242
	var city = load("res://scenes/city.tscn").instantiate()
	root.add_child(city)
	await process_frame
	var terrain = city.get_node("Terrain")
	var roads = city.get_node("Roads")
	var buildings = city.get_node("Buildings")
	var renderer = city.get_node("Buildings/BuildingRenderer")
	var hud = city.get_node("HUD")
	var camera: Camera3D = city.get_node("CameraRig/Camera3D")
	var guard := 0
	while (terrain.is_generating() or not roads.is_map_ready() or not buildings.is_map_ready()) and guard < 900:
		await process_frame
		guard += 1
	_check(buildings.is_map_ready(), "building system is ready")

	# --- Definitions and generated geometry ---------------------------------
	_check(BuildingCatalog.count() == 12, "catalog has twelve building types")
	var category_counts := [0, 0, 0, 0]
	var styles: Dictionary = {}
	var all_unique := true
	var seen_ids: Dictionary = {}
	for definition in BuildingCatalog.all():
		var type_id := String(definition["id"])
		var category := int(definition["category"])
		category_counts[category] += 1
		styles[String(definition["style"])] = true
		if seen_ids.has(type_id):
			all_unique = false
		seen_ids[type_id] = true
		var arrays := BuildingGeometry.build_preview(definition, Vector2.ZERO, 0, 2.0, 0.5)
		var geometry_ok: bool = not arrays.is_empty() and arrays[Mesh.ARRAY_VERTEX].size() > 0
		if geometry_ok:
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for index in indices:
				if int(index) < 0 or int(index) >= vertices.size():
					geometry_ok = false
		_check(geometry_ok, "%s has real generated geometry" % type_id)
	_check(all_unique, "building type ids are unique")
	_check(styles.size() == 12, "all twelve architectural styles are distinct")
	for category in 4:
		_check(int(category_counts[category]) == 3, "category %d has three types" % category)

	# --- HUD wiring ----------------------------------------------------------
	var buildings_tab: Button = hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/Tabs/BuildingsTab")
	var roads_tab: Button = hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/Tabs/RoadsTab")
	var building_list: VBoxContainer = hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/BuildingContent/BuildingList")
	var category_buttons := [
		hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/BuildingContent/CategoryRow/ResButton"),
		hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/BuildingContent/CategoryRow/ComButton"),
		hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/BuildingContent/CategoryRow/IndButton"),
		hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/BuildingContent/CategoryRow/PubButton"),
	]
	buildings_tab.emit_signal("pressed")
	await process_frame
	_check(hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/BuildingContent").visible, "building tab shows building controls")
	_check(not hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/RoadContent").visible, "building tab hides road controls")
	_check(hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/Header/Title").text == "BUILDINGS", "dock title follows the tab")
	for category in 4:
		category_buttons[category].emit_signal("pressed")
		await process_frame
		var first := BuildingCatalog.first_for_category(category)
		_check(buildings.selected_type == String(first["id"]), "category %d selects its first type" % category)
		_check(buildings.tool == BuildingSystem.Tool.PLACE, "category %d starts placement" % category)
		_check(building_list.get_child_count() == 3, "category %d lists three types" % category)
	_check(building_list.get_child(0).text.contains("School"), "public list shows School first")
	building_list.get_child(2).emit_signal("pressed")
	await process_frame
	_check(buildings.selected_type == "townhall", "clicking a type selects it")
	roads_tab.emit_signal("pressed")
	await process_frame
	_check(hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/RoadContent").visible, "road tab restores road controls")
	_check(hud.is_screen_over_ui(Vector2(100, 140)), "HUD reports the dock as interface")
	_check(not hud.is_screen_over_ui(Vector2(700, 400)), "map area is not interface")
	buildings.set_tool(BuildingSystem.Tool.NONE)
	buildings.set_type("cottage")

	# --- Roads, then one building per category ------------------------------
	var spots: Array[Vector2] = []
	for z in range(-45, 46, 1):
		for x in range(-45, 46, 1):
			var p := Vector2(float(x), float(z))
			if terrain.get_height_at(p.x, p.y) > terrain.water_level + 1.2 and terrain.get_slope_at(p.x, p.y) < 0.12:
				spots.append(p)
	_check(spots.size() > 100, "building test has enough flat land")
	_check(_build_test_road(roads, terrain, spots, 0), "first construction road builds")

	var placed_types: Array[String] = []
	for type_id in ["cottage", "shop", "factory", "townhall"]:
		var plan := _find_building_plan(roads, buildings, type_id)
		if plan.is_empty():
			for attempt in 3:
				if not _build_test_road(roads, terrain, spots, attempt):
					continue
				plan = _find_building_plan(roads, buildings, type_id)
				if not plan.is_empty():
					break
		_check(not plan.is_empty(), "%s finds a valid plot" % type_id)
		if plan.is_empty():
			continue
		var ok: bool = buildings.place_building(type_id, plan["center"], int(plan["rotation"]))
		_check(ok, "%s builds" % type_id)
		if ok:
			placed_types.append(type_id)
	await process_frame
	buildings.update_visibility(terrain.get_loaded_chunk_coords())
	var instances = buildings.get_network().instances
	_check(instances.size() == 4, "one building per category is committed")
	_check(placed_types.size() == 4, "all four categories constructed")
	var stats: Dictionary = buildings.get_stats()
	_check(int(stats["residential"]) == 1 and int(stats["commercial"]) == 1, "residential and commercial counts")
	_check(int(stats["industrial"]) == 1 and int(stats["public"]) == 1, "industrial and public counts")
	_check(int(stats["no_access"]) == 0, "every placed building has road access")
	_check(hud.get_node("Root/Margin/Stack/Workspace/Dock/Pad/Stack/Header/BuildingStats").text.contains("BUILDING"), "HUD building count is updated")

	var accessible := true
	var rotations_ok := true
	for instance in instances:
		if not instance.access or instance.access_distance > BuildingNetwork.ACCESS_MAX_DISTANCE:
			accessible = false
		if instance.rotation % 90 != 0:
			rotations_ok = false
		var entrance: Vector2 = instance.center + instance.front_vector() * (instance.depth * 0.5 + BuildingNetwork.ENTRANCE_OFFSET)
		if instance.access_point.distance_to(entrance) > BuildingNetwork.ACCESS_MAX_DISTANCE + 0.2:
			accessible = false
	_check(accessible, "entrances connect to a road within range")
	_check(rotations_ok, "building rotations snap to 90 degrees")
	_check(renderer.get_built_tile_count() > 0 and renderer.get_triangle_count() > 500, "building meshes are built")
	_check(renderer.get_draw_call_estimate() <= renderer.get_visible_tile_count() * 5 + 5, "draw calls follow the tile count")
	print("VERIFY_BUILDINGS count=%d tiles=%d tris=%d" % [instances.size(), renderer.get_built_tile_count(), renderer.get_triangle_count()])

	# --- Invalid placements --------------------------------------------------
	var first_instance = instances[0]
	var overlap: Dictionary = buildings.plan_placement(first_instance.center, first_instance.type_id, first_instance.rotation)
	_check(not bool(overlap.get("valid", false)) and String(overlap.get("reason", "")).contains("OVERLAP"), "overlapping building is rejected")
	var outside: Dictionary = buildings.plan_placement(Vector2(999, 999), "cottage", 0)
	_check(not bool(outside.get("valid", false)) and String(outside.get("reason", "")).contains("OUTSIDE"), "outside-the-map building is rejected")
	var water_spot := Vector2.ZERO
	var found_water := false
	for p in spots:
		if terrain.get_height_at(p.x, p.y) <= terrain.water_level + 0.1:
			water_spot = p
			found_water = true
			break
	if not found_water:
		water_spot = Vector2(31, 31)
	var water: Dictionary = buildings.plan_placement(water_spot, "cottage", 0)
	_check(not bool(water.get("valid", false)) and String(water.get("reason", "")).contains("WATER"), "water building is rejected")
	var no_road_reason := ""
	for p in spots:
		if terrain.get_base_height_at(p.x, p.y) < terrain.water_level + 2.2 or terrain.get_slope_at(p.x, p.y) > 0.07:
			continue
		var hit: Dictionary = roads.get_network().nearest_edge(p, 30.0)
		if hit.is_empty() or float(hit["distance"]) <= 16.0:
			continue
		var no_road: Dictionary = buildings.plan_placement(p, "cottage", 0)
		if not bool(no_road.get("valid", false)) and String(no_road.get("reason", "")).contains("ROAD"):
			no_road_reason = String(no_road["reason"])
			break
	_check(no_road_reason != "", "building without a road is rejected")
	var road_edge = null
	for edge_id in roads.get_network().edges:
		road_edge = roads.get_network().edges[edge_id]
		break
	if road_edge != null:
		var on_road: Dictionary = buildings.plan_placement(road_edge.points[road_edge.points.size() / 2], "cottage", 0)
		_check(not bool(on_road.get("valid", false)) and String(on_road.get("reason", "")).contains("ROAD"), "building on a road is rejected")
		var block_reason := ""
		for direction in [Vector2(30, 0), Vector2(0, 30), Vector2(21, 21), Vector2(21, -21)]:
			var blocker: Dictionary = roads.plan_segment(first_instance.center - direction, first_instance.center + direction, first_instance.center, 0, false)
			if not bool(blocker.get("valid", false)) and String(blocker.get("reason", "")).contains("BUILDING"):
				block_reason = String(blocker["reason"])
				break
		_check(block_reason != "", "new road cannot cross a building")
		_check(bool(roads.building_road_check.call(first_instance.center, 1.0)), "road system asks the building system about footprints")

	# --- Selection and demolition -------------------------------------------
	_check(roads.save_network(), "city save with buildings writes before demolition")
	var selected_id: int = int(first_instance.id)
	buildings.select_instance(selected_id)
	_check(buildings.get_selected_id() == selected_id, "building selection works")
	var before_demolish: int = instances.size()
	var before_tris: int = renderer.get_triangle_count()
	var demolished: bool = buildings.demolish_instance(selected_id)
	_check(demolished and buildings.get_network().instances.size() == before_demolish - 1, "building demolition removes the instance")
	buildings.update_visibility(terrain.get_loaded_chunk_coords())
	_check(renderer.get_triangle_count() < before_tris, "demolition rebuilds the geometry")
	_check(buildings.get_selected_id() == 0, "demolition clears the selection")

	# --- Save/load and strict corruption handling ---------------------------
	_check(roads.load_network(), "valid building save restores the demolished one")
	_check(buildings.get_network().instances.size() == 4, "load restores all four buildings")
	var instances_after = buildings.get_network().instances
	var ids := {}
	var save_ok := true
	for instance in instances_after:
		if ids.has(instance.id):
			save_ok = false
		ids[instance.id] = true
	_check(ids.size() == 4, "loaded building ids are unique")
	_check(roads.save_network(), "city save with buildings re-writes after loading")
	var file := FileAccess.open("user://road_network.json", FileAccess.READ)
	var valid_text := file.get_as_text()
	file.close()
	var parsed_save = JSON.parse_string(valid_text)
	var valid_data: Dictionary = parsed_save if parsed_save is Dictionary else {}
	_check(valid_data is Dictionary and int(valid_data.get("version", 0)) == 2, "city save version is 2")
	_check(valid_data is Dictionary and valid_data.get("buildings") is Array and valid_data["buildings"].size() == 4, "city save contains four buildings")
	if valid_data is Dictionary and valid_data.get("buildings") is Array and not valid_data["buildings"].is_empty():
		var entry: Dictionary = valid_data["buildings"][0]
		for key in ["id", "type", "x", "z", "rotation", "width", "depth", "height", "foundation"]:
			save_ok = save_ok and entry.has(key)
	_check(save_ok, "building entries store id, type, transform, dimensions and height")

	var edge_count: int = roads.get_network().edges.size()
	var building_count: int = buildings.get_network().instances.size()
	var dup: Dictionary = valid_data.duplicate(true)
	if valid_data.get("buildings") is Array and valid_data["buildings"].size() >= 2:
		dup["buildings"][1]["id"] = dup["buildings"][0]["id"]
	else:
		_check(false, "valid save has at least two buildings for corruption tests")
	_expect_save_rejected(roads, buildings, dup, "duplicate building id", edge_count, building_count)
	var bad_type: Dictionary = valid_data.duplicate(true)
	bad_type["buildings"][0]["type"] = "spaceship"
	_expect_save_rejected(roads, buildings, bad_type, "unknown building type", edge_count, building_count)
	var bad_rotation: Dictionary = valid_data.duplicate(true)
	bad_rotation["buildings"][0]["rotation"] = 45
	_expect_save_rejected(roads, buildings, bad_rotation, "rotation not in 90 degree steps", edge_count, building_count)
	var bad_width: Dictionary = valid_data.duplicate(true)
	bad_width["buildings"][0]["width"] = 99.0
	_expect_save_rejected(roads, buildings, bad_width, "width that does not match the type", edge_count, building_count)
	var overlap_data: Dictionary = valid_data.duplicate(true)
	var copy: Dictionary = overlap_data["buildings"][0].duplicate(true)
	copy["id"] = 999999
	overlap_data["buildings"].append(copy)
	_expect_save_rejected(roads, buildings, overlap_data, "overlapping saved buildings", edge_count, building_count)
	var bad_network: Dictionary = valid_data.duplicate(true)
	bad_network["network"]["nodes"][0]["id"] = 0
	_expect_save_rejected(roads, buildings, bad_network, "corrupt road node", edge_count, building_count)
	var bad_edges: Dictionary = valid_data.duplicate(true)
	bad_edges["network"]["edges"][0]["a"] = 999999
	_expect_save_rejected(roads, buildings, bad_edges, "corrupt road edge reference", edge_count, building_count)
	var bad_seed: Dictionary = valid_data.duplicate(true)
	bad_seed["seed"] = "not-a-seed"
	_expect_save_rejected(roads, buildings, bad_seed, "invalid map seed", edge_count, building_count)
	var bad_version: Dictionary = valid_data.duplicate(true)
	bad_version["version"] = 99
	_expect_save_rejected(roads, buildings, bad_version, "unknown save version", edge_count, building_count)
	var no_network: Dictionary = valid_data.duplicate(true)
	no_network.erase("network")
	_expect_save_rejected(roads, buildings, no_network, "missing road network", edge_count, building_count)
	var bad_buildings: Dictionary = valid_data.duplicate(true)
	bad_buildings["buildings"] = "not a list"
	_expect_save_rejected(roads, buildings, bad_buildings, "buildings that are not a list", edge_count, building_count)
	var v1_with_buildings: Dictionary = valid_data.duplicate(true)
	v1_with_buildings["version"] = 1
	_expect_save_rejected(roads, buildings, v1_with_buildings, "version 1 with building data", edge_count, building_count)
	_write_city_save_text("{ this is not json")
	_check(not roads.load_network(), "malformed JSON is rejected")
	_check(roads.get_network().edges.size() == edge_count and buildings.get_network().instances.size() == building_count, "malformed JSON keeps the current city")
	_write_city_save_text("[1, 2, 3]")
	_check(not roads.load_network(), "JSON that is not an object is rejected")
	_write_city_save_text(valid_text)
	_check(roads.load_network(), "the valid save loads again after corruption tests")
	_check(buildings.get_network().instances.size() == 4, "valid buildings survive the corruption tests")

	# Older roads-only saves stay compatible.
	var v1: Dictionary = valid_data.duplicate(true)
	v1["version"] = 1
	v1.erase("buildings")
	_write_city_save(v1)
	_check(roads.load_network(), "a roads-only version 1 save still loads")
	_check(roads.get_network().edges.size() == edge_count, "version 1 keeps the road network")
	_check(buildings.get_network().instances.size() == 0, "version 1 clears building data")
	var v2_roads: Dictionary = valid_data.duplicate(true)
	v2_roads.erase("buildings")
	_write_city_save(v2_roads)
	_check(roads.load_network(), "a roads-only version 2 save still loads")
	_check(roads.get_network().edges.size() == edge_count, "roads-only version 2 keeps roads")
	_write_city_save_text(valid_text)
	_check(roads.load_network(), "valid save restored for the remaining checks")

	# --- Controls ------------------------------------------------------------
	buildings.set_type("cottage")
	buildings.set_placement_rotation(0)
	var rotation_before: int = buildings.get_placement_rotation()
	var key := InputEventKey.new()
	key.keycode = KEY_R
	key.pressed = true
	Input.parse_input_event(key)
	await process_frame
	_check((buildings.get_placement_rotation() + 360 - rotation_before) % 360 == 90, "keyboard R rotates the preview 90 degrees")
	var b_key := InputEventKey.new()
	b_key.keycode = KEY_B
	b_key.pressed = true
	Input.parse_input_event(b_key)
	await process_frame
	_check(buildings.get_tool() == BuildingSystem.Tool.NONE, "keyboard B leaves placement")
	var x_key := InputEventKey.new()
	x_key.keycode = KEY_X
	x_key.pressed = true
	Input.parse_input_event(x_key)
	await process_frame
	_check(buildings.get_tool() == BuildingSystem.Tool.SELECT, "keyboard X selects the select tool")
	buildings.set_tool(BuildingSystem.Tool.NONE)

	buildings.set_type("cottage")
	var mouse_plan := _find_building_plan(roads, buildings, "cottage", camera, terrain)
	if not mouse_plan.is_empty():
		var screen_point := _project_plot(camera, terrain, mouse_plan["center"])
		var count_before: int = buildings.get_network().instances.size()
		if screen_point.x > 350.0 and screen_point.x < 1050.0 and screen_point.y > 90.0 and screen_point.y < 560.0:
			var motion := InputEventMouseMotion.new()
			motion.position = screen_point
			get_root().push_input(motion, true)
			await process_frame
			_check(buildings._renderer.has_preview(), "hovering a valid plot shows a placement preview")
			var mouse := InputEventMouseButton.new()
			mouse.button_index = MOUSE_BUTTON_LEFT
			mouse.pressed = true
			mouse.position = screen_point
			get_root().push_input(mouse, true)
			await process_frame
			_check(buildings.get_network().instances.size() == count_before + 1, "mouse click places the building under the cursor")
		else:
			_check(false, "chosen building plot is on screen")
	buildings.set_type("cottage")
	var touch_plan := _find_building_plan(roads, buildings, "cottage", camera, terrain)
	if not touch_plan.is_empty():
		var touch_screen := _project_plot(camera, terrain, touch_plan["center"])
		var count_before_touch: int = buildings.get_network().instances.size()
		var dock_touch := InputEventScreenTouch.new()
		dock_touch.index = 0
		dock_touch.device = 1
		dock_touch.position = Vector2(100, 140)
		dock_touch.pressed = true
		get_root().push_input(dock_touch, true)
		await process_frame
		dock_touch.pressed = false
		get_root().push_input(dock_touch, true)
		await process_frame
		_check(buildings.get_network().instances.size() == count_before_touch, "touch on the HUD does not place a building")
		var touch := InputEventScreenTouch.new()
		touch.index = 0
		touch.device = 1
		touch.position = touch_screen
		touch.pressed = true
		get_root().push_input(touch, true)
		await process_frame
		touch.pressed = false
		get_root().push_input(touch, true)
		await process_frame
		_check(buildings.get_network().instances.size() == count_before_touch + 1, "touch tap places the building")

	# --- Access recalculation after road demolition --------------------------
	var road_lost := false
	if not buildings.get_network().instances.is_empty():
		var target = buildings.get_network().instances[0]
		var access_edge = target.access_edge_id
		if access_edge >= 0 and roads.get_network().edges.has(access_edge):
			var demo: Dictionary = roads.plan_demolition(target.access_point)
			if bool(demo.get("valid", false)):
				roads.build_plan(demo)
				road_lost = not target.access
	_check(road_lost, "demolishing the access road clears building access")
	_check(int(buildings.get_stats()["no_access"]) >= 1, "HUD stats report buildings without access")

	var perf_start := Time.get_ticks_usec()
	if not buildings.get_network().instances.is_empty():
		var probe = buildings.get_network().instances[0]
		for i in 2000:
			buildings.plan_placement(probe.center, probe.type_id, probe.rotation)
	var cache_us := Time.get_ticks_usec() - perf_start
	var tile_start := Time.get_ticks_usec()
	BuildingGeometry.build_tiles(buildings.get_network().instances, 16.0, Vector2(-48, -48))
	var tile_us := Time.get_ticks_usec() - tile_start
	print("VERIFY_BUILD_PERF cached_plan_us=%d build_tiles_us=%d tris=%d" % [cache_us, tile_us, renderer.get_triangle_count()])

	city.queue_free()
	await process_frame


func _build_test_road(roads, terrain, spots: Array[Vector2], skip: int) -> bool:
	var plans: Array = []
	for i in range(0, spots.size(), 5):
		for j in range(i + 1, spots.size(), 9):
			var c0: Vector2 = spots[i]
			var c1: Vector2 = spots[j]
			var distance := c0.distance_to(c1)
			if distance < 30.0 or distance > 44.0:
				continue
			if terrain.get_base_height_at(c0.x, c0.y) < terrain.water_level + 2.0 or terrain.get_base_height_at(c1.x, c1.y) < terrain.water_level + 1.6:
				continue
			var plan: Dictionary = roads.plan_segment(c0, c1, c0.lerp(c1, 0.5), 0, false)
			if bool(plan.get("valid", false)):
				plans.append(plan)
				if plans.size() >= 24:
					break
		if plans.size() >= 24:
			break
	if plans.size() <= skip:
		return false
	return roads.build_plan(plans[skip])


func _find_building_plan(roads: RoadSystem, buildings: BuildingSystem, type_id: String, camera: Camera3D = null, terrain = null) -> Dictionary:
	var network := roads.get_network()
	for edge_id in network.edges:
		var edge: RoadNetwork.EdgeData = network.edges[edge_id]
		var a: Vector2 = edge.points[0]
		var b: Vector2 = edge.points[edge.points.size() - 1]
		var tangent := (b - a).normalized()
		var normal := Vector2(-tangent.y, tangent.x)
		for fi in range(3, 19):
			var f := float(fi) * 0.05
			for lateral in [11.0, 13.0, 15.0, 17.0, 19.0, -11.0, -13.0, -15.0, -17.0, -19.0]:
				for rotation in [0, 180, 90, 270]:
					var center: Vector2 = a.lerp(b, f) + normal * lateral
					var plan: Dictionary = buildings.plan_placement(center, type_id, rotation)
					if not bool(plan.get("valid", false)):
						continue
					if camera != null and terrain != null:
						var screen := _project_plot(camera, terrain, center)
						if screen.x < 360.0 or screen.x > 1040.0 or screen.y < 100.0 or screen.y > 550.0:
							continue
					return plan
	return {}


func _project_plot(camera: Camera3D, terrain, center: Vector2) -> Vector2:
	var height: float = terrain.get_height_at(center.x, center.y)
	return camera.unproject_position(Vector3(center.x, height + 0.5, center.y))


func _write_city_save(data: Dictionary) -> void:
	_write_city_save_text(JSON.stringify(data, "  "))


func _write_city_save_text(text: String) -> void:
	var file := FileAccess.open("user://road_network.json", FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _expect_save_rejected(roads, buildings, data: Dictionary, label: String, edge_count: int, building_count: int) -> void:
	_write_city_save(data)
	var ok: bool = roads.load_network()
	_check(not ok, label + " is rejected")
	_check(not roads.has_pending_load(), label + " does not queue a partial load")
	_check(roads.get_network().edges.size() == edge_count, label + " keeps the road network")
	_check(buildings.get_network().instances.size() == building_count, label + " keeps the buildings")


func _check(condition: bool, label: String) -> void:
	if condition:
		return
	_failures += 1
	push_error("VERIFY FAILED: " + label)
	print("VERIFY FAILED: ", label)


func _finish() -> void:
	print("VERIFY_RESULT failures=", _failures)
	quit(1 if _failures > 0 else 0)
