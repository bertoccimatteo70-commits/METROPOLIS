class_name BuildingSystem
extends Node3D
## Building construction: placement planning, road access, terrain pads,
## selection, demolition, save data and input.
##
## Placement is planned before it is committed. Invalid clicks never change
## the building data or the terrain.

signal placement_changed(info: Dictionary)
signal buildings_changed(stats: Dictionary)
signal tool_changed(tool: int, type_id: String)
signal selection_changed(info: Dictionary)
signal toast_requested(message: String)

enum Tool { NONE, PLACE, SELECT, DEMOLISH }

const ROAD_SETBACK := 1.9
const PAD_BLEND := 1.4
const MAX_FOUNDATION := 4.0
const MAP_MARGIN := 0.75
const SNAP := 0.5

var network := BuildingNetwork.new()
var tool := Tool.NONE
var selected_type := "cottage"
var placement_rotation := 0

var _terrain: CityTerrain
var _camera: IsometricCameraRig
var _props: CityProps
var _roads: RoadSystem
var _renderer: BuildingRenderer
var _map_ready := false
var _map_width := 0
var _map_height := 0
var _version := 0
var _hover_world := Vector2.INF
var _hover_screen := Vector2.INF
var _current_plan: Dictionary = {}
var _plan_cache: Dictionary = {}
var _plan_cache_key := ""
var _preview_key := ""
var _selected_id := 0
var _manual_rotation := false
var _applying_save := false
var _touch_count := 0
var _touch_start := Vector2.ZERO
var _touch_moved := false
var _touch_multi := false

## City callback that regrades the world with road and building pads.
var regrade_world: Callable
## City callback that reports whether a screen point is over the HUD.
var ui_block_check: Callable


func _ready() -> void:
	_renderer = BuildingRenderer.new()
	_renderer.name = "BuildingRenderer"
	add_child(_renderer)
	var first := BuildingCatalog.first_for_category(0)
	if not first.is_empty():
		selected_type = String(first["id"])
	set_process(false)


func setup(terrain: CityTerrain, camera: IsometricCameraRig, props: CityProps, roads: RoadSystem) -> void:
	_terrain = terrain
	_camera = camera
	_props = props
	_roads = roads
	_renderer.setup(terrain)


func on_generation_started() -> void:
	_map_ready = false
	set_tool(Tool.NONE)
	network.clear()
	_selected_id = 0
	_current_plan = {}
	_plan_cache_key = ""
	_preview_key = ""
	_renderer.clear_preview()
	_renderer.clear_selection()
	_renderer.set_layer_visible(false)
	_apply_props_mask()
	_emit_stats()
	_emit_selection()
	_emit_placement()


func on_map_ready(seed_value: int, width: int, height: int) -> void:
	_map_width = width
	_map_height = height
	_map_ready = true
	_invalidate_plans()
	_renderer.set_layer_visible(true)
	_renderer.set_network(network)
	_apply_props_mask()
	_emit_stats()
	_emit_placement()


func update_visibility(chunks: Array[Vector2i] = []) -> void:
	if not _map_ready:
		return
	var list := chunks
	if list.is_empty() and _terrain != null:
		list = _terrain.get_loaded_chunk_coords()
	_renderer.update_visibility(list)


func clear() -> void:
	network.clear()
	_selected_id = 0
	_current_plan = {}
	_plan_cache_key = ""
	_preview_key = ""
	_version += 1
	_renderer.clear_preview()
	_renderer.clear_selection()
	_renderer.set_network(network)
	_apply_props_mask()
	_emit_stats()
	_emit_selection()
	_emit_placement()
	if _tool_place() and _map_ready and _hover_screen != Vector2.INF:
		_update_hover(_hover_screen)


func set_tool(value: int) -> void:
	value = clampi(value, Tool.NONE, Tool.DEMOLISH)
	if value == Tool.PLACE and BuildingCatalog.get_definition(selected_type).is_empty():
		var first := BuildingCatalog.first_for_category(0)
		if not first.is_empty():
			selected_type = String(first["id"])
	tool = value
	_preview_key = ""
	if tool == Tool.PLACE and _selected_id != 0:
		select_instance(0)
	if tool != Tool.PLACE:
		_renderer.clear_preview()
		_current_plan = {}
	else:
		_manual_rotation = false
		if _hover_world != Vector2.INF:
			placement_rotation = _suggest_rotation(_hover_world, selected_type)
	tool_changed.emit(tool, selected_type)
	_emit_placement()
	if tool == Tool.PLACE and _hover_world != Vector2.INF and _hover_screen != Vector2.INF:
		_update_hover(_hover_screen)


func set_type(type_id: String) -> void:
	var definition := BuildingCatalog.get_definition(type_id)
	if definition.is_empty():
		return
	if _selected_id != 0:
		select_instance(0)
	selected_type = type_id
	tool = Tool.PLACE
	_manual_rotation = false
	_current_plan = {}
	_plan_cache_key = ""
	_preview_key = ""
	if _hover_world != Vector2.INF:
		placement_rotation = _suggest_rotation(_hover_world, selected_type)
	tool_changed.emit(tool, selected_type)
	_emit_placement()
	if _hover_world != Vector2.INF and _hover_screen != Vector2.INF:
		_update_hover(_hover_screen)


func set_category(category: int) -> void:
	var definition := BuildingCatalog.first_for_category(clampi(category, 0, 3))
	if not definition.is_empty():
		set_type(String(definition["id"]))


func set_placement_rotation(value: int) -> void:
	placement_rotation = wrapi(value, 0, 360)
	placement_rotation = (placement_rotation / 90) * 90
	_manual_rotation = true
	_preview_key = ""
	_invalidate_plans()
	if _tool_place() and _hover_world != Vector2.INF and _hover_screen != Vector2.INF:
		_update_hover(_hover_screen)
	else:
		_emit_placement()


func rotate_placement() -> void:
	if tool == Tool.NONE:
		return
	placement_rotation = (placement_rotation + 90) % 360
	_manual_rotation = true
	_preview_key = ""
	_invalidate_plans()
	if _hover_world != Vector2.INF and _hover_screen != Vector2.INF:
		_update_hover(_hover_screen)
	else:
		_emit_placement()


func handle_escape() -> bool:
	if tool != Tool.NONE:
		set_tool(Tool.NONE)
		return true
	if _selected_id != 0:
		select_instance(0)
		return true
	return false


func get_network() -> BuildingNetwork:
	return network


func get_tool() -> int:
	return tool


func get_placement_rotation() -> int:
	return placement_rotation


func get_selected_type() -> String:
	return selected_type


func get_selected_id() -> int:
	return _selected_id


func get_hover_world() -> Vector2:
	return _hover_world


func is_map_ready() -> bool:
	return _map_ready


func get_stats() -> Dictionary:
	var stats := network.network_stats()
	stats["selected_id"] = _selected_id
	stats["selected_name"] = ""
	var selected := network.find_by_id(_selected_id)
	if selected != null:
		stats["selected_name"] = String(selected.definition.get("name", ""))
	return stats


# ---------------------------------------------------------------------------
# Placement planning
# ---------------------------------------------------------------------------

func plan_placement(center: Vector2, type_id := "", rotation_deg := -1) -> Dictionary:
	if not _map_ready:
		return _invalid("MAP IS NOT READY")
	if type_id == "":
		type_id = selected_type
	if rotation_deg < 0:
		rotation_deg = placement_rotation
	var definition := BuildingCatalog.get_definition(type_id)
	if definition.is_empty():
		return _invalid("UNKNOWN BUILDING TYPE")
	var snapped := Vector2(roundf(center.x / SNAP) * SNAP, roundf(center.y / SNAP) * SNAP)
	var rotation_value := wrapi(rotation_deg, 0, 360)
	rotation_value = (rotation_value / 90) * 90
	var key := "%s|%.2f|%.2f|%d|%d" % [type_id, snapped.x, snapped.y, rotation_value, _version]
	if key == _plan_cache_key and not _plan_cache.is_empty():
		return _plan_cache
	var plan := _plan_core(snapped, type_id, rotation_value, definition)
	_plan_cache_key = key
	_plan_cache = plan
	return plan


func _plan_core(center: Vector2, type_id: String, rotation_value: int, definition: Dictionary) -> Dictionary:
	var width := float(definition["width"])
	var depth := float(definition["depth"])
	var corners := BuildingNetwork.corners_for(center, rotation_value, width, depth)
	var half_width := float(_map_width) * 0.5 - MAP_MARGIN
	var half_height := float(_map_height) * 0.5 - MAP_MARGIN
	for corner in corners:
		if absf(corner.x) > half_width or absf(corner.y) > half_height:
			return _invalid("BUILDING IS OUTSIDE THE MAP")
	var base_low := INF
	var base_high := -INF
	var current_low := INF
	var current_high := -INF
	for sample in _footprint_samples(center, rotation_value, width, depth):
		var base_height := _terrain.get_base_height_at(sample.x, sample.y)
		base_low = minf(base_low, base_height)
		base_high = maxf(base_high, base_height)
		var current := _terrain.get_height_at(sample.x, sample.y)
		current_low = minf(current_low, current)
		current_high = maxf(current_high, current)
	if base_low < _terrain.water_level + 0.3:
		return _invalid("BUILDING WOULD BE IN THE WATER")
	if base_high - base_low > 5.2:
		return _invalid("GROUND IS TOO ROUGH FOR THIS BUILDING")
	var pad_height := maxf(current_high, _terrain.water_level + 0.45)
	var foundation := maxf(pad_height - current_low, 0.35) + 0.2
	if foundation > MAX_FOUNDATION:
		return _invalid("THE FOUNDATION WOULD BE TOO DEEP")
	if network.overlaps(type_id, center, rotation_value):
		return _invalid("OVERLAPS ANOTHER BUILDING")
	var road_network := _roads.get_network() if _roads != null else null
	if road_network != null and BuildingNetwork.road_conflict(corners, road_network, ROAD_SETBACK):
		return _invalid("TOO CLOSE TO A ROAD")
	var access := _find_access(center, rotation_value, depth, road_network)
	if not bool(access.get("valid", false)):
		return _invalid(String(access.get("reason", "NO ROAD ACCESS")))
	return {
		"valid": true,
		"reason": "",
		"type_id": type_id,
		"definition": definition,
		"center": center,
		"rotation": rotation_value,
		"width": width,
		"depth": depth,
		"pad_height": pad_height,
		"foundation": foundation,
		"access": true,
		"access_point": access["point"],
		"access_distance": access["distance"],
		"access_edge_id": access["edge_id"],
		"cost": int(definition["cost"]),
		"base_version": _version,
	}


func _find_access(center: Vector2, rotation_value: int, depth: float, road_network: RoadNetwork) -> Dictionary:
	if road_network == null:
		return {"valid": false, "reason": "NO ROAD NETWORK"}
	var angle := deg_to_rad(float(rotation_value))
	var front := Vector2(sin(angle), cos(angle)).normalized()
	var entrance := center + front * (depth * 0.5 + 0.55)
	var best := INF
	var best_point := Vector2.ZERO
	var best_edge := -1
	for edge_id in road_network.edges:
		var edge: RoadNetwork.EdgeData = road_network.edges[edge_id]
		if edge.points.size() < 2:
			continue
		for i in edge.points.size() - 1:
			var point := Geometry2D.get_closest_point_to_segment(entrance, edge.points[i], edge.points[i + 1])
			if front.dot(point - center) <= depth * 0.5:
				continue
			var distance := entrance.distance_to(point)
			var minimum := RoadNetwork.total_half(edge.road_class) + 0.15
			if distance < minimum or distance > BuildingNetwork.ACCESS_MAX_DISTANCE:
				continue
			if distance < best:
				best = distance
				best_point = point
				best_edge = edge.id
	if best_edge < 0:
		return {"valid": false, "reason": "ENTRANCE NEEDS A ROAD IN FRONT"}
	return {"valid": true, "point": best_point, "distance": best, "edge_id": best_edge}


func _suggest_rotation(center: Vector2, type_id: String) -> int:
	var best := placement_rotation
	var best_distance := INF
	var definition := BuildingCatalog.get_definition(type_id)
	if definition.is_empty():
		return best
	var snapped := Vector2(roundf(center.x / SNAP) * SNAP, roundf(center.y / SNAP) * SNAP)
	var road_network := _roads.get_network() if _roads != null else null
	for candidate in [0, 90, 180, 270]:
		var plan := _plan_core(snapped, type_id, candidate, definition)
		if bool(plan.get("valid", false)):
			return candidate
		# A plan rejected only because the entrance faces the wrong way has no
		# access fields. Probe the road directly so auto-facing still works.
		if road_network != null:
			var access := _find_access(snapped, candidate, float(definition["depth"]), road_network)
			if bool(access.get("valid", false)) and float(access["distance"]) < best_distance:
				best_distance = float(access["distance"])
				best = candidate
	return best


func build_plan(plan: Dictionary) -> bool:
	if plan.is_empty() or not bool(plan.get("valid", false)):
		return false
	if int(plan.get("base_version", -1)) != _version:
		toast_requested.emit("THE MAP CHANGED · TRY AGAIN")
		return false
	var definition: Dictionary = plan.get("definition", {})
	if definition.is_empty():
		return false
	var road_network := _roads.get_network() if _roads != null else null
	var instance := network.add_instance(
		String(plan["type_id"]), Vector2(plan["center"]), int(plan["rotation"]), road_network,
		float(plan["pad_height"]), float(plan["foundation"])
	)
	if instance == null:
		return false
	_version += 1
	_invalidate_plans()
	_preview_key = ""
	_renderer.clear_preview()
	_current_plan = {}
	_regrade()
	_renderer.set_network(network)
	_apply_props_mask()
	_emit_stats()
	toast_requested.emit("%s BUILT · %s" % [
		String(definition.get("name", "BUILDING")).to_upper(),
		_format_number(int(definition.get("cost", 0))),
	])
	_emit_placement()
	if _tool_place() and _hover_world != Vector2.INF and _hover_screen != Vector2.INF:
		_update_hover(_hover_screen)
	return true


func place_building(type_id: String, center: Vector2, rotation_deg := 0) -> bool:
	var plan := plan_placement(center, type_id, rotation_deg)
	if not bool(plan.get("valid", false)):
		return false
	return build_plan(plan)


func plan_demolition_at(world: Vector2) -> Dictionary:
	var instance := network.find_at(world)
	if instance == null:
		return _invalid("NO BUILDING HERE")
	return {
		"valid": true,
		"demolition": true,
		"instance": instance,
		"type_id": instance.type_id,
		"definition": instance.definition,
		"center": instance.center,
		"rotation": instance.rotation,
		"width": instance.width,
		"depth": instance.depth,
		"pad_height": instance.pad_height,
		"cost": 0,
		"base_version": _version,
	}


func demolish_instance(id: int) -> bool:
	var instance := network.find_by_id(id)
	if instance == null:
		return false
	if not network.remove_instance(id):
		return false
	_version += 1
	_invalidate_plans()
	_preview_key = ""
	if _selected_id == id:
		_selected_id = 0
		_renderer.clear_selection()
		_emit_selection()
	_regrade()
	_renderer.set_network(network)
	_apply_props_mask()
	_emit_stats()
	toast_requested.emit("%s DEMOLISHED" % String(instance.definition.get("name", "BUILDING")).to_upper())
	_emit_placement()
	if _tool_place() and _hover_world != Vector2.INF and _hover_screen != Vector2.INF:
		_update_hover(_hover_screen)
	return true


func demolish_selected() -> bool:
	if _selected_id == 0:
		return false
	return demolish_instance(_selected_id)


func select_instance(id: int) -> void:
	if id == 0 or network.find_by_id(id) == null:
		_selected_id = 0
		_renderer.clear_selection()
		_emit_selection()
		return
	_selected_id = id
	_renderer.show_selection(network.find_by_id(id))
	_emit_selection()


func select_at(world: Vector2) -> bool:
	var instance := network.find_at(world)
	if instance == null:
		select_instance(0)
		return false
	select_instance(instance.id)
	return true


func get_building_at(world: Vector2) -> BuildingNetwork.Instance:
	return network.find_at(world)


func on_roads_changed() -> void:
	if not _map_ready:
		return
	_version += 1
	_invalidate_plans()
	_preview_key = ""
	network.refresh_all_access(_roads.get_network() if _roads != null else null)
	_emit_stats()
	_emit_selection()
	if _tool_place() and _hover_world != Vector2.INF and _hover_screen != Vector2.INF:
		_update_hover(_hover_screen)


func blocks_road(point: Vector2, radius: float) -> bool:
	for instance in network.instances:
		var distance := BuildingNetwork.point_to_obb_distance(point, instance.center, instance.rotation, instance.width, instance.depth)
		if distance < radius:
			return true
	return false


# ---------------------------------------------------------------------------
# Terrain pads and props
# ---------------------------------------------------------------------------

func get_grade_strokes() -> Array:
	var strokes: Array = []
	for instance in network.instances:
		strokes.append({
			"kind": "rect",
			"center": instance.center,
			"half_w": instance.width * 0.5 + 0.1,
			"half_d": instance.depth * 0.5 + 0.1,
			"rotation": deg_to_rad(float(instance.rotation)),
			"height": instance.pad_height,
			"blend": PAD_BLEND,
		})
	return strokes


func _regrade() -> void:
	if regrade_world.is_valid():
		regrade_world.call()


func _apply_props_mask() -> void:
	if _props == null:
		return
	var blocked: Dictionary = {}
	for instance in network.instances:
		var radius := maxf(instance.width, instance.depth) * 0.5 + 1.4
		_mark_cells(blocked, instance.center, radius)
	_props.set_building_blocked(blocked)


func _mark_cells(blocked: Dictionary, point: Vector2, radius: float) -> void:
	var cell := 2.0
	var min_x := floori((point.x - radius) / cell)
	var max_x := floori((point.x + radius) / cell)
	var min_z := floori((point.y - radius) / cell)
	var max_z := floori((point.y + radius) / cell)
	for z in range(min_z, max_z + 1):
		for x in range(min_x, max_x + 1):
			blocked[Vector2i(x, z)] = true


# ---------------------------------------------------------------------------
# Save data
# ---------------------------------------------------------------------------

func to_save_data() -> Array:
	return network.to_entries()


## Returns an empty string when the saved buildings are valid. Any invalid
## entry rejects the whole load.
func validate_save_data(data: Dictionary, road_network: RoadNetwork, map_width: int, map_height: int) -> String:
	if not data.has("buildings"):
		return ""
	var parsed := BuildingNetwork.parse_entries(data.get("buildings"), road_network, _terrain, map_width, map_height)
	if not bool(parsed.get("ok", false)):
		return String(parsed.get("error", "invalid buildings"))
	return ""


func apply_save_data(data: Dictionary, road_network: RoadNetwork, map_width: int, map_height: int) -> bool:
	_applying_save = true
	if not data.has("buildings"):
		network.clear()
		_selected_id = 0
		_version += 1
		_invalidate_plans()
		_renderer.clear_selection()
		_renderer.set_network(network)
		_apply_props_mask()
		_emit_stats()
		_emit_selection()
		_emit_placement()
		_applying_save = false
		return true
	var parsed := BuildingNetwork.parse_entries(data.get("buildings"), road_network, _terrain, map_width, map_height)
	if not bool(parsed.get("ok", false)):
		_applying_save = false
		toast_requested.emit("BUILDINGS REJECTED · " + String(parsed.get("error", "INVALID DATA")).to_upper())
		return false
	network = parsed["network"]
	_map_width = map_width
	_map_height = map_height
	_selected_id = 0
	_version += 1
	_invalidate_plans()
	_renderer.clear_selection()
	_renderer.set_network(network)
	_apply_props_mask()
	_emit_stats()
	_emit_selection()
	_emit_placement()
	_applying_save = false
	return true


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _map_ready or tool == Tool.NONE:
		return
	if event is InputEventScreenTouch:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if ui_block_check.is_valid() and bool(ui_block_check.call(event.position)):
			_touch_count = 0
			_touch_moved = true
			return
		if event.pressed:
			if _touch_count == 0:
				_touch_start = event.position
				_touch_moved = false
				_touch_multi = false
			else:
				_touch_multi = true
			_touch_count += 1
		else:
			_touch_count = maxi(_touch_count - 1, 0)
			if _touch_count == 0:
				if not _touch_moved and not _touch_multi:
					_click_at_screen(event.position)
				_touch_multi = false
	elif event is InputEventScreenDrag:
		if event.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if ui_block_check.is_valid() and bool(ui_block_check.call(event.position)):
			return
		if _touch_start.distance_to(event.position) > 14.0:
			_touch_moved = true
		if tool == Tool.PLACE:
			_update_hover(event.position)


func _unhandled_input(event: InputEvent) -> void:
	if not _map_ready:
		return
	if event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if tool == Tool.PLACE or tool == Tool.SELECT or tool == Tool.DEMOLISH:
			_update_hover(event.position)
	elif event is InputEventMouseButton and event.pressed and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if handle_escape():
				get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT and tool != Tool.NONE:
			_click_at_screen(event.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.keycode
		if code == KEY_B:
			if tool == Tool.PLACE:
				set_tool(Tool.NONE)
			else:
				set_type(selected_type)
			get_viewport().set_input_as_handled()
		elif code == KEY_R and tool != Tool.NONE:
			rotate_placement()
			get_viewport().set_input_as_handled()
		elif code == KEY_X:
			if tool == Tool.SELECT:
				set_tool(Tool.NONE)
			else:
				set_tool(Tool.SELECT)
			get_viewport().set_input_as_handled()
		elif code == KEY_DELETE and _selected_id != 0:
			demolish_selected()
			get_viewport().set_input_as_handled()
		elif code in [KEY_ENTER, KEY_KP_ENTER] and tool == Tool.PLACE:
			if not _current_plan.is_empty() and bool(_current_plan.get("valid", false)):
				build_plan(_current_plan)
			get_viewport().set_input_as_handled()


func _click_at_screen(screen: Vector2) -> void:
	_update_hover(screen)
	match tool:
		Tool.PLACE:
			if not _current_plan.is_empty() and bool(_current_plan.get("valid", false)):
				build_plan(_current_plan)
			else:
				var plan := plan_placement(_hover_world, selected_type, placement_rotation)
				toast_requested.emit(String(plan.get("reason", "CANNOT BUILD HERE")))
		Tool.SELECT:
			var hit := _pick_building_screen(screen)
			if hit == null:
				toast_requested.emit("NO BUILDING THERE")
				select_instance(0)
				return
			select_instance(hit.id)
		Tool.DEMOLISH:
			var hit := _pick_building_screen(screen)
			if hit == null:
				toast_requested.emit("NO BUILDING HERE")
				return
			demolish_instance(hit.id)


func _update_hover(screen: Vector2) -> void:
	_hover_screen = screen
	var world := _pick_world(screen)
	_hover_world = world
	if world == Vector2.INF:
		_renderer.clear_preview()
		_emit_placement()
		return
	if tool == Tool.PLACE:
		_refresh_preview()
	elif tool == Tool.SELECT or tool == Tool.DEMOLISH:
		var hit := _pick_building_screen(screen)
		if hit != null:
			_renderer.show_selection(hit)
			var info := _plan_info({
				"valid": true,
				"type_id": hit.type_id,
				"definition": hit.definition,
				"access": hit.access,
				"access_distance": hit.access_distance,
			}, "CLICK TO DEMOLISH" if tool == Tool.DEMOLISH else "CLICK TO SELECT")
			info["hover_name"] = String(hit.definition.get("name", "BUILDING"))
			placement_changed.emit(info)
			_current_plan = {}
		else:
			_renderer.clear_selection()
			if _selected_id != 0:
				_renderer.show_selection(network.find_by_id(_selected_id))
			_emit_placement()


func _refresh_preview() -> void:
	var plan := plan_placement(_hover_world, selected_type, placement_rotation)
	if not bool(plan.get("valid", false)) and not _manual_rotation:
		var suggested := _suggest_rotation(_hover_world, selected_type)
		if suggested != placement_rotation:
			placement_rotation = suggested
			plan = plan_placement(_hover_world, selected_type, placement_rotation)
	_current_plan = plan if bool(plan.get("valid", false)) else {}
	var definition := BuildingCatalog.get_definition(selected_type)
	if definition.is_empty():
		_renderer.clear_preview()
		return
	var center: Vector2 = plan.get("center", _hover_world)
	var key := "%s|%.1f|%.1f|%d|%d|%s" % [selected_type, center.x, center.y, placement_rotation, _version, bool(plan.get("valid", false))]
	if key == _preview_key and _renderer.has_preview():
		var info_cached := _plan_info(plan, "CLICK TO BUILD" if bool(plan.get("valid", false)) else "MOVE TO A VALID PLOT")
		info_cached["hover_name"] = String(definition.get("name", "BUILDING"))
		placement_changed.emit(info_cached)
		return
	_preview_key = key
	var pad_height := float(plan.get("pad_height", _terrain.get_height_at(center.x, center.y)))
	var foundation := float(plan.get("foundation", 0.35))
	var parts: Array = [BuildingGeometry.build_preview(definition, center, placement_rotation, pad_height, foundation)]
	if bool(plan.get("valid", false)) and plan.has("access_point"):
		parts.append(BuildingGeometry.build_access_line(
			center + Vector2(sin(deg_to_rad(float(placement_rotation))), cos(deg_to_rad(float(placement_rotation)))) * (float(definition["depth"]) * 0.5 + 0.55),
			plan["access_point"],
			float(plan.get("pad_height", 0.0)),
		))
	_renderer.show_preview(parts, bool(plan.get("valid", false)))
	var info := _plan_info(plan, "CLICK TO BUILD" if bool(plan.get("valid", false)) else "MOVE TO A VALID PLOT")
	info["hover_name"] = String(definition.get("name", "BUILDING"))
	placement_changed.emit(info)


func _pick_world(screen: Vector2) -> Vector2:
	if _camera == null or _terrain == null:
		return Vector2.INF
	var camera := _camera.camera
	if camera == null:
		return Vector2.INF
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	if absf(direction.y) < 0.0001:
		return Vector2.INF
	var t := -origin.y / direction.y
	var point := origin + direction * t
	for i in 4:
		var height := _terrain.get_height_at(point.x, point.z)
		t = (height - origin.y) / direction.y
		point = origin + direction * t
	return Vector2(point.x, point.z)


func _pick_building_screen(screen: Vector2) -> BuildingNetwork.Instance:
	if _camera == null:
		return null
	var camera := _camera.camera
	if camera == null:
		return null
	var origin := camera.project_ray_origin(screen)
	var direction := camera.project_ray_normal(screen)
	var best: BuildingNetwork.Instance = null
	var best_t := INF
	for instance in network.instances:
		var angle := deg_to_rad(float(instance.rotation))
		var basis := Basis(Vector3.UP, angle)
		var center3 := Vector3(instance.center.x, instance.pad_height, instance.center.y)
		var local_origin := basis.inverse() * (origin - center3)
		var local_direction := basis.inverse() * direction
		var half_height := (float(instance.definition.get("height", 4.0)) + 4.8) * 0.5
		var half := Vector3(instance.width * 0.5, half_height, instance.depth * 0.5)
		var t := _ray_box(local_origin, local_direction, Vector3(0, half_height - 0.3, 0), half)
		if t >= 0.0 and t < best_t:
			best_t = t
			best = instance
	return best


func _ray_box(origin: Vector3, direction: Vector3, center: Vector3, half: Vector3) -> float:
	var minimum := center - half
	var maximum := center + half
	var tmin := 0.0
	var tmax := INF
	for axis in 3:
		var d: float = direction[axis]
		var o: float = origin[axis]
		if absf(d) < 0.000001:
			if o < minimum[axis] or o > maximum[axis]:
				return -1.0
			continue
		var t1 := (minimum[axis] - o) / d
		var t2 := (maximum[axis] - o) / d
		if t1 > t2:
			var swap := t1
			t1 = t2
			t2 = swap
		tmin = maxf(tmin, t1)
		tmax = minf(tmax, t2)
		if tmin > tmax:
			return -1.0
	return tmin


# ---------------------------------------------------------------------------
# HUD helpers
# ---------------------------------------------------------------------------

func _emit_placement() -> void:
	if tool == Tool.NONE:
		placement_changed.emit({
			"tool": Tool.NONE, "type_id": selected_type, "name": "", "stage_label": "SELECT A BUILDING TYPE",
			"valid": true, "reason": "", "cost": 0, "width": 0.0, "depth": 0.0,
			"access": false, "access_distance": 0.0, "hover_name": "", "can_cancel": false,
		})
		return
	var definition := BuildingCatalog.get_definition(selected_type)
	var info := _plan_info({
		"valid": true,
		"type_id": selected_type,
		"definition": definition,
		"access": false,
	}, "CLICK THE GROUND TO PLACE")
	info["can_cancel"] = true
	placement_changed.emit(info)


func _plan_info(plan: Dictionary, stage_text: String) -> Dictionary:
	var definition: Dictionary = plan.get("definition", {})
	var valid := bool(plan.get("valid", false))
	var access := bool(plan.get("access", false))
	var reason := ""
	if not valid:
		reason = String(plan.get("reason", "CANNOT BUILD HERE"))
	return {
		"tool": tool,
		"type_id": String(plan.get("type_id", selected_type)),
		"name": String(definition.get("name", "")),
		"category": int(definition.get("category", 0)),
		"stage_label": stage_text,
		"valid": valid,
		"reason": reason,
		"cost": int(plan.get("cost", 0)),
		"width": float(plan.get("width", 0.0)),
		"depth": float(plan.get("depth", 0.0)),
		"access": access,
		"access_distance": float(plan.get("access_distance", 0.0)),
		"hover_name": String(plan.get("hover_name", "")),
		"can_cancel": tool != Tool.NONE,
	}


func _emit_stats() -> void:
	buildings_changed.emit(get_stats())


func _emit_selection() -> void:
	var instance := network.find_by_id(_selected_id)
	if instance == null:
		selection_changed.emit({"selected": false})
		return
	selection_changed.emit({
		"selected": true,
		"id": instance.id,
		"type_id": instance.type_id,
		"name": String(instance.definition.get("name", "")),
		"category": int(instance.definition.get("category", 0)),
		"cost": int(instance.definition.get("cost", 0)),
		"width": instance.width,
		"depth": instance.depth,
		"rotation": instance.rotation,
		"access": instance.access,
		"access_distance": instance.access_distance,
	})


func _invalidate_plans() -> void:
	_plan_cache_key = ""
	_plan_cache = {}
	_current_plan = {}


func _tool_place() -> bool:
	return tool == Tool.PLACE


func _invalid(reason: String) -> Dictionary:
	return {"valid": false, "reason": reason}


func _format_number(value: int) -> String:
	var text := str(absi(value))
	var result := ""
	while text.length() > 3:
		result = "," + text.substr(text.length() - 3) + result
		text = text.substr(0, text.length() - 3)
	return ("-" if value < 0 else "") + text + result


func _footprint_samples(center: Vector2, rotation_value: int, width: float, depth: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	result.append(center)
	var angle := deg_to_rad(float(rotation_value))
	var right := Vector2(cos(angle), -sin(angle))
	var up := Vector2(sin(angle), cos(angle))
	for sx in [-0.5, 0.0, 0.5]:
		for sz in [-0.5, 0.0, 0.5]:
			if sx == 0.0 and sz == 0.0:
				continue
			result.append(center + right * width * sx + up * depth * sz)
	return result
