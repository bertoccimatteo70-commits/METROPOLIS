class_name RoadSystem
extends Node3D
## Road construction: placement planning, validation, save/load, terrain
## grading, mesh rendering and input. The network data is separate from the
## geometry and from the renderer.
##
## Placement is planned on a copy of the network. A copy becomes the live
## network only when the plan is valid, so a rejected click can never leave a
## half-built junction behind.

signal placement_changed(info: Dictionary)
signal network_changed(stats: Dictionary)
signal tool_changed(tool: int, road_class: int)
signal terrain_reshaped
signal toast_requested(message: String)
signal map_reload_requested(seed_value: int, map_size: int)

enum Tool { NONE, STRAIGHT, CURVE, ROUNDABOUT, DEMOLISH }
enum Stage { IDLE, WAIT_END, WAIT_BEND }

const SAVE_PATH := "user://road_network.json"
const SAVE_VERSION := 2
const MIN_SAVE_VERSION := 1
const MAX_GRADE := 0.19
const MAX_TERRAIN_DELTA := 4.0
const WATER_MARGIN := 0.22
const SHOULDER_BLEND := 3.2
const MAX_CROSSINGS := 4
const JUNCTION_CLEARANCE := 2.0
const ROUNDABOUT_COST := 4800
const PREVIEW_VALID := Color(0.30, 0.95, 0.62, 0.48)
const PREVIEW_INVALID := Color(1.0, 0.36, 0.30, 0.48)
const PREVIEW_NEUTRAL := Color(0.75, 0.90, 1.0, 0.55)
const PREVIEW_DEMOLISH := Color(1.0, 0.28, 0.22, 0.55)

var network := RoadNetwork.new()
var tool := Tool.NONE
var stage := Stage.IDLE
var road_class := RoadNetwork.CLASS_STREET

var _terrain: CityTerrain
var _camera: IsometricCameraRig
var _props: CityProps
var _renderer: RoadRenderer
var _map_ready := false
var _seed := 0
var _map_width := 0
var _map_height := 0
var _version := 0
var _start_world := Vector2.INF
var _end_world := Vector2.INF
var _hover_world := Vector2.INF
var _hover_screen := Vector2.INF
var _current_plan: Dictionary = {}
var _pending_load: Dictionary = {}

var _touch_count := 0
var _touch_start := Vector2.ZERO
var _touch_moved := false
var _touch_multi := false

## Optional city hooks. Roads work alone in unit tests; the city scene wires
## these callables so road edits include building pads and city saves include
## buildings without coupling the two data models.
var grading_extra_provider: Callable
var building_road_check: Callable
var city_save_provider: Callable
var city_save_validator: Callable
var city_save_applier: Callable
var city_save_clearer: Callable
var ui_block_check: Callable


func _ready() -> void:
	_renderer = RoadRenderer.new()
	_renderer.name = "RoadRenderer"
	add_child(_renderer)
	_map_ready = false
	set_process(false)


func setup(terrain: CityTerrain, camera: IsometricCameraRig, props: CityProps) -> void:
	_terrain = terrain
	_camera = camera
	_props = props
	_renderer.setup(terrain)


func on_generation_started() -> void:
	_map_ready = false
	cancel_placement()
	set_tool(Tool.NONE)
	_renderer.clear_preview()
	_renderer.set_layer_visible(false)
	if _camera != null:
		_camera.set_build_mode(false)


func on_map_ready(seed_value: int, width: int, height: int) -> void:
	_seed = seed_value
	_map_width = width
	_map_height = height
	_map_ready = true
	_renderer.setup(_terrain)
	_renderer.set_layer_visible(true)
	var loaded := false
	if not _pending_load.is_empty():
		var data := _pending_load
		_pending_load = {}
		if _load_data_matches(data):
			loaded = _network_from_data(data)
		else:
			toast_requested.emit("SAVE BELONGS TO ANOTHER MAP")
	if not loaded:
		if city_save_clearer.is_valid():
			city_save_clearer.call()
		network.clear()
		_version += 1
		_apply_terrain_grading()
		_renderer.set_network(network)
		_apply_props_mask()
		update_visibility()
		_emit_stats()
	_emit_placement()


func set_tool(value: int) -> void:
	value = clampi(value, Tool.NONE, Tool.DEMOLISH)
	tool = value
	cancel_placement()
	if _camera != null:
		_camera.set_build_mode(tool != Tool.NONE)
	tool_changed.emit(tool, road_class)
	if tool == Tool.NONE:
		_renderer.clear_preview()
	_emit_placement()


func set_road_class(value: int) -> void:
	road_class = clampi(value, RoadNetwork.CLASS_STREET, RoadNetwork.CLASS_AVENUE)
	tool_changed.emit(tool, road_class)
	_emit_placement()


func handle_escape() -> bool:
	if stage != Stage.IDLE:
		cancel_placement()
		return true
	if tool != Tool.NONE:
		set_tool(Tool.NONE)
		return true
	return false


func cancel_placement() -> void:
	stage = Stage.IDLE
	_start_world = Vector2.INF
	_end_world = Vector2.INF
	_current_plan = {}
	if _renderer != null:
		_renderer.clear_preview()
	_emit_placement()


func get_network() -> RoadNetwork:
	return network


func get_tool() -> int:
	return tool


func get_stage() -> int:
	return stage


func get_hover_world() -> Vector2:
	return _hover_world


func is_map_ready() -> bool:
	return _map_ready


func has_pending_load() -> bool:
	return not _pending_load.is_empty()


func clear_pending_load() -> void:
	_pending_load = {}


# ---------------------------------------------------------------------------
# Placement planning
# ---------------------------------------------------------------------------

func plan_segment(start_world: Vector2, end_world: Vector2, bend_world: Vector2, class_id: int, curved: bool) -> Dictionary:
	class_id = clampi(class_id, RoadNetwork.CLASS_STREET, RoadNetwork.CLASS_AVENUE)
	var work := network.duplicate_network()
	var start_snap := _snap_endpoint(work, start_world)
	if start_snap.has("invalid"):
		return _invalid("START: " + String(start_snap["reason"]))
	var end_snap := _snap_endpoint(work, end_world)
	if end_snap.has("invalid"):
		return _invalid("END: " + String(end_snap["reason"]))
	if start_snap.has("node") and end_snap.has("node") and start_snap["node"].id == end_snap["node"].id:
		return _invalid("BOTH ENDS ARE THE SAME JUNCTION")
	var start_point: Vector2 = start_snap["point"]
	var end_point: Vector2 = end_snap["point"]
	if start_point.distance_to(end_point) < RoadNetwork.MIN_ROAD_LENGTH:
		return _invalid("ROAD IS TOO SHORT")
	var control := start_point.lerp(end_point, 0.5)
	if curved:
		control = RoadNetwork.clamp_control(start_point, end_point, bend_world)
	var path := _build_curve_path(start_point, control, end_point)
	var length: float = path["length"]
	if length < RoadNetwork.MIN_ROAD_LENGTH:
		return _invalid("ROAD IS TOO SHORT")
	var start_trim := _endpoint_trim(work, start_snap, class_id)
	var end_trim := _endpoint_trim(work, end_snap, class_id)
	if length < start_trim + end_trim + 1.0:
		return _invalid("ROAD IS TOO SHORT FOR ITS JUNCTIONS")
	var start_height: float = start_snap["height"]
	var end_height: float = end_snap["height"]
	if absf(end_height - start_height) / length > MAX_GRADE:
		return _invalid("SLOPE IS TOO STEEP")

	var bounds_reason := _validate_bounds_and_ground(path, class_id, start_height, end_height)
	if bounds_reason != "":
		return _invalid(bounds_reason)
	var crossings := _find_crossings(work, path, start_point, end_point)
	if crossings.has("invalid"):
		return _invalid(String(crossings["reason"]))
	var cross_list: Array = crossings["list"]
	var overlap_reason := _validate_overlaps(work, path, class_id, start_point, end_point, cross_list)
	if overlap_reason != "":
		return _invalid(overlap_reason)
	var start_node_id: int = start_snap["node"].id if start_snap.has("node") else -1
	var end_node_id: int = end_snap["node"].id if end_snap.has("node") else -1
	var junction_reason := _validate_other_nodes(work, path, class_id, start_point, end_point, cross_list, start_node_id, end_node_id)
	if junction_reason != "":
		return _invalid(junction_reason)

	# All checks passed: create nodes at new endpoints, then split every road
	# that the new curve crosses. The existing roads keep their height at the
	# crossing, so they never kink.
	var start_node := _resolve_snap_node(work, start_snap)
	var end_node := _resolve_snap_node(work, end_snap)
	if start_node == null or end_node == null or start_node.id == end_node.id:
		return _invalid("INVALID ROAD ENDS")
	var crossing_nodes: Array = []
	for crossing in cross_list:
		var node := work.split_edge(int(crossing["edge_id"]), float(crossing["t_edge"]))
		if node == null:
			return _invalid("COULD NOT JOIN ROADS")
		crossing_nodes.append({"t": float(crossing["t_new"]), "node": node})
	crossing_nodes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t"]) < float(b["t"]))
	var node_chain: Array = [start_node]
	for entry in crossing_nodes:
		node_chain.append(entry["node"])
	node_chain.append(end_node)
	var t_chain: Array = [0.0]
	for entry in crossing_nodes:
		t_chain.append(float(entry["t"]))
	t_chain.append(1.0)

	var new_edges: Array[int] = []
	for i in node_chain.size() - 1:
		var a: RoadNetwork.NodeData = node_chain[i]
		var b: RoadNetwork.NodeData = node_chain[i + 1]
		if a.id == b.id:
			continue
		var pieces := RoadNetwork.bezier_segment(start_point, control, end_point, float(t_chain[i]), float(t_chain[i + 1]))
		var port_a: float = start_snap["angle"] if i == 0 and start_snap["mode"] == "roundabout" else RoadNetwork.PORT_NONE
		var port_b: float = end_snap["angle"] if i == node_chain.size() - 2 and end_snap["mode"] == "roundabout" else RoadNetwork.PORT_NONE
		var edge := work.add_edge(a.id, b.id, class_id, pieces[1], port_a, port_b)
		if edge == null:
			return _invalid("ROAD CONNECTION FAILED")
		new_edges.append(edge.id)
	if new_edges.is_empty():
		return _invalid("ROAD IS TOO SHORT")
	var built_length := 0.0
	var cost := 0
	for edge_id in new_edges:
		var edge: RoadNetwork.EdgeData = work.edges[edge_id]
		built_length += edge.length
		cost += int(round(edge.length * RoadNetwork.cost_per_metre(class_id)))
	var new_node_ids: Array[int] = []
	if String(start_snap["mode"]) == "new" or String(start_snap["mode"]) == "split":
		new_node_ids.append(start_node.id)
	if String(end_snap["mode"]) == "new" or String(end_snap["mode"]) == "split":
		new_node_ids.append(end_node.id)
	for entry in crossing_nodes:
		new_node_ids.append(entry["node"].id)
	return {
		"valid": true,
		"reason": "",
		"network": work,
		"new_edge_ids": new_edges,
		"new_node_ids": new_node_ids,
		"start_point": start_point,
		"end_point": end_point,
		"start_height": start_height,
		"end_height": end_height,
		"length": built_length,
		"cost": cost,
		"class": class_id,
		"crossings": crossing_nodes.size(),
		"base_version": _version,
	}


func plan_roundabout(world: Vector2) -> Dictionary:
	if not _map_ready:
		return _invalid("MAP IS NOT READY")
	var point := Vector2(roundf(world.x), roundf(world.y))
	var outer := RoadNetwork.roundabout_outer_sidewalk()
	var half_width := float(_map_width) * 0.5
	var half_height := float(_map_height) * 0.5
	if point.x - outer < -half_width + 1.0 or point.x + outer > half_width - 1.0:
		return _invalid("ROUNDABOUT IS OUTSIDE THE MAP")
	if point.y - outer < -half_height + 1.0 or point.y + outer > half_height - 1.0:
		return _invalid("ROUNDABOUT IS OUTSIDE THE MAP")
	var height := _terrain.get_height_at(point.x, point.y)
	var low := height
	var high := height
	for i in 8:
		var angle := TAU * float(i) / 8.0
		var sample := point + Vector2(cos(angle), sin(angle)) * outer
		var sample_height := _terrain.get_height_at(sample.x, sample.y)
		low = minf(low, sample_height)
		high = maxf(high, sample_height)
		if sample_height < _terrain.water_level + WATER_MARGIN:
			return _invalid("ROUNDABOUT IS IN WATER")
	if high - low > MAX_TERRAIN_DELTA:
		return _invalid("GROUND IS TOO ROUGH FOR A ROUNDABOUT")
	if building_road_check.is_valid() and bool(building_road_check.call(point, outer + 0.4)):
		return _invalid("ROUNDABOUT WOULD HIT A BUILDING")
	var work := network.duplicate_network()
	for node_id in work.nodes:
		var node: RoadNetwork.NodeData = work.nodes[node_id]
		var node_half := RoadNetwork.roundabout_outer_sidewalk() if node.roundabout else work.node_trim_radius(node)
		var clearance := outer + node_half + 2.0
		if node.position.distance_to(point) < clearance:
			return _invalid("TOO CLOSE TO AN EXISTING JUNCTION")
	for edge_id in work.edges:
		var edge: RoadNetwork.EdgeData = work.edges[edge_id]
		if _distance_to_polyline(point, edge.points) < outer + RoadNetwork.total_half(edge.road_class) + 1.0:
			return _invalid("TOO CLOSE TO AN EXISTING ROAD")
	var node := work.add_node(point, height, true)
	return {
		"valid": true,
		"reason": "",
		"network": work,
		"new_edge_ids": [],
		"new_node_ids": [node.id],
		"start_point": point,
		"end_point": point,
		"start_height": height,
		"end_height": height,
		"length": 0.0,
		"cost": ROUNDABOUT_COST,
		"class": RoadNetwork.CLASS_AVENUE,
		"crossings": 0,
		"roundabout": true,
		"base_version": _version,
	}


func plan_demolition(world: Vector2) -> Dictionary:
	if not _map_ready:
		return _invalid("MAP IS NOT READY")
	var best_roundabout: RoadNetwork.NodeData = null
	for node_id in network.nodes:
		var node: RoadNetwork.NodeData = network.nodes[node_id]
		if not node.roundabout:
			continue
		if node.position.distance_to(world) <= RoadNetwork.roundabout_outer_sidewalk() + 0.6:
			if best_roundabout == null or node.position.distance_to(world) < best_roundabout.position.distance_to(world):
				best_roundabout = node
	if best_roundabout != null:
		var work := network.duplicate_network()
		var removed_edges := 0
		for edge_id in best_roundabout.edges.duplicate():
			if work.edges.has(edge_id):
				work.remove_edge(edge_id)
				removed_edges += 1
		work.remove_node(best_roundabout.id)
		work.remove_orphans()
		return {
			"valid": true,
			"reason": "",
			"network": work,
			"new_edge_ids": [],
			"new_node_ids": [],
			"start_point": best_roundabout.position,
			"end_point": best_roundabout.position,
			"start_height": best_roundabout.height,
			"end_height": best_roundabout.height,
			"length": 0.0,
			"cost": 0,
			"class": RoadNetwork.CLASS_AVENUE,
			"crossings": 0,
			"demolition": true,
			"roundabout": true,
			"removed_edges": removed_edges,
			"base_version": _version,
		}
	var hit := network.nearest_edge(world, 8.0)
	if hit.is_empty():
		return _invalid("NO ROAD HERE")
	var edge: RoadNetwork.EdgeData = network.edges[hit["edge_id"]]
	if float(hit["distance"]) > RoadNetwork.total_half(edge.road_class) + 1.0:
		return _invalid("NO ROAD HERE")
	var work := network.duplicate_network()
	work.remove_edge(edge.id)
	work.remove_orphans()
	return {
		"valid": true,
		"reason": "",
		"network": work,
		"new_edge_ids": [],
		"new_node_ids": [],
		"start_point": hit["point"],
		"end_point": hit["point"],
		"start_height": _terrain.get_height_at(hit["point"].x, hit["point"].y),
		"end_height": _terrain.get_height_at(hit["point"].x, hit["point"].y),
		"length": edge.length,
		"cost": 0,
		"class": edge.road_class,
		"crossings": 0,
		"demolition": true,
		"edge_id": edge.id,
		"removed_edges": 1,
		"base_version": _version,
	}


func build_plan(plan: Dictionary) -> bool:
	if plan.is_empty() or not bool(plan.get("valid", false)):
		return false
	if int(plan.get("base_version", -1)) != _version:
		return false
	var next_network = plan.get("network")
	if not next_network is RoadNetwork:
		return false
	network = next_network
	_version += 1
	var message := "ROAD BUILT"
	if bool(plan.get("demolition", false)):
		message = "ROUNDABOUT REMOVED" if bool(plan.get("roundabout", false)) else "ROAD REMOVED"
	elif bool(plan.get("roundabout", false)):
		message = "ROUNDABOUT BUILT"
	else:
		message += " · %d m · %s" % [int(round(float(plan.get("length", 0.0)))), _format_cost(int(plan.get("cost", 0)))]
	_renderer.clear_preview()
	stage = Stage.IDLE
	_start_world = Vector2.INF
	_end_world = Vector2.INF
	_current_plan = {}
	_apply_terrain_grading()
	_renderer.set_network(network)
	_apply_props_mask()
	update_visibility()
	_emit_stats()
	_emit_placement()
	toast_requested.emit(message)
	return true


# ---------------------------------------------------------------------------
# Save and load
# ---------------------------------------------------------------------------

func save_network() -> bool:
	if not _map_ready:
		toast_requested.emit("MAP IS NOT READY")
		return false
	var buildings: Array = []
	if city_save_provider.is_valid():
		var provided = city_save_provider.call()
		if not provided is Array:
			toast_requested.emit("THE BUILDING SAVE DATA IS INVALID")
			return false
		buildings = provided
	var data := {
		"version": SAVE_VERSION,
		"seed": _seed,
		"width": _map_width,
		"height": _map_height,
		"network": network.to_dict(),
		"buildings": buildings,
		"saved_at": Time.get_datetime_string_from_system(true),
	}
	if city_save_validator.is_valid():
		var error := String(city_save_validator.call(data, network, _map_width, _map_height))
		if error != "":
			toast_requested.emit("SAVE REJECTED · " + error.to_upper())
			return false
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		toast_requested.emit("COULD NOT WRITE THE CITY SAVE")
		return false
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	var stats := network.network_stats()
	var road_count := int(stats["edges"])
	toast_requested.emit("CITY SAVED · %d %s · %d %s" % [
		road_count, "ROAD" if road_count == 1 else "ROADS",
		buildings.size(), "BUILDING" if buildings.size() == 1 else "BUILDINGS",
	])
	return true


func load_network() -> bool:
	if not _map_ready:
		toast_requested.emit("MAP IS NOT READY")
		return false
	if not FileAccess.file_exists(SAVE_PATH):
		toast_requested.emit("NO SAVED CITY FOUND")
		return false
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		toast_requested.emit("COULD NOT READ THE CITY SAVE")
		return false
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		toast_requested.emit("THE CITY SAVE IS CORRUPT")
		return false
	var parsed = json.data
	if not parsed is Dictionary:
		toast_requested.emit("THE CITY SAVE IS CORRUPT")
		return false
	if not RoadNetwork._is_integral(parsed.get("version")):
		toast_requested.emit("THE CITY SAVE HAS AN UNKNOWN VERSION")
		return false
	var version := int(parsed.get("version"))
	if version < MIN_SAVE_VERSION or version > SAVE_VERSION:
		toast_requested.emit("THE CITY SAVE HAS AN UNKNOWN VERSION")
		return false
	var raw_network = parsed.get("network")
	if not raw_network is Dictionary:
		toast_requested.emit("THE CITY SAVE IS CORRUPT")
		return false
	var check := RoadNetwork.new()
	if not check.from_dict(raw_network):
		toast_requested.emit("THE CITY SAVE IS CORRUPT · " + RoadNetwork.validate_dict(raw_network).to_upper())
		return false
	var seed_value = parsed.get("seed")
	var width_value = parsed.get("width")
	var height_value = parsed.get("height")
	if not RoadNetwork._is_integral(seed_value) or int(seed_value) <= 0:
		toast_requested.emit("THE CITY SAVE HAS NO VALID MAP SEED")
		return false
	if not RoadNetwork._is_integral(width_value) or not RoadNetwork._is_integral(height_value):
		toast_requested.emit("THE CITY SAVE HAS NO VALID MAP SIZE")
		return false
	var width := int(width_value)
	var height := int(height_value)
	if width != height or width < Settings.MIN_MAP_SIZE or width > Settings.MAX_MAP_SIZE:
		toast_requested.emit("THE CITY SAVE IS INVALID FOR THIS GAME")
		return false
	var half := float(width) * 0.5 + 2.0
	for node_id in check.nodes:
		var node: RoadNetwork.NodeData = check.nodes[node_id]
		if absf(node.position.x) > half or absf(node.position.y) > half:
			toast_requested.emit("THE CITY SAVE DOES NOT MATCH ITS MAP")
			return false
	# Older city saves are roads-only. Version 1 never had buildings, and the
	# Day 3 version 2 format also omitted the key. Both stay loadable; a
	# buildings value that is present but malformed is still rejected.
	if version >= 2 and parsed.has("buildings") and not parsed.get("buildings") is Array:
		toast_requested.emit("THE CITY SAVE IS CORRUPT · BUILDINGS ARE INVALID")
		return false
	if version >= 2:
		if city_save_validator.is_valid():
			var error := String(city_save_validator.call(parsed, check, width, height))
			if error != "":
				toast_requested.emit("SAVE REJECTED · " + error.to_upper())
				return false
	elif parsed.has("buildings"):
		toast_requested.emit("THE CITY SAVE VERSION HAS UNEXPECTED BUILDINGS")
		return false
	_pending_load = parsed
	if _load_data_matches(parsed):
		return _apply_pending_load()
	toast_requested.emit("GENERATING THE SAVED MAP…")
	map_reload_requested.emit(int(seed_value), width)
	return true


func _load_data_matches(data: Dictionary) -> bool:
	return int(data.get("seed", -1)) == _seed \
		and int(data.get("width", -1)) == _map_width \
		and int(data.get("height", -1)) == _map_height


func _apply_pending_load() -> bool:
	var data := _pending_load
	_pending_load = {}
	return _network_from_data(data)


func _network_from_data(data: Dictionary) -> bool:
	var raw_network = data.get("network")
	if not raw_network is Dictionary:
		toast_requested.emit("THE CITY SAVE IS CORRUPT")
		return false
	var candidate := RoadNetwork.new()
	if not candidate.from_dict(raw_network):
		toast_requested.emit("THE CITY SAVE IS CORRUPT")
		return false
	var width := int(data.get("width", _map_width))
	var height := int(data.get("height", _map_height))
	var half_width := float(width) * 0.5 + 2.0
	var half_height := float(height) * 0.5 + 2.0
	for node_id in candidate.nodes:
		var node: RoadNetwork.NodeData = candidate.nodes[node_id]
		if absf(node.position.x) > half_width or absf(node.position.y) > half_height:
			toast_requested.emit("THE CITY SAVE DOES NOT MATCH THIS MAP")
			return false
	if city_save_validator.is_valid():
		var extra_error := String(city_save_validator.call(data, candidate, width, height))
		if extra_error != "":
			toast_requested.emit("SAVE REJECTED · " + extra_error.to_upper())
			return false
	var previous_network := network
	network = candidate
	if city_save_applier.is_valid():
		if not bool(city_save_applier.call(data, network, width, height)):
			network = previous_network
			toast_requested.emit("THE SAVED BUILDINGS COULD NOT BE LOADED")
			return false
	_version += 1
	cancel_placement()
	_apply_terrain_grading()
	_renderer.set_network(network)
	_apply_props_mask()
	update_visibility()
	_emit_stats()
	var stats := network.network_stats()
	var road_count := int(stats["edges"])
	toast_requested.emit("CITY LOADED · %d %s" % [road_count, "ROAD" if road_count == 1 else "ROADS"])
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
		_update_hover(event.position)


func _unhandled_input(event: InputEvent) -> void:
	if not _map_ready:
		return
	if event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if tool != Tool.NONE:
			_update_hover(event.position)
	elif event is InputEventMouseButton and event.pressed and event.device != InputEvent.DEVICE_ID_EMULATION:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if stage != Stage.IDLE:
				cancel_placement()
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT and tool != Tool.NONE:
			_click_at_screen(event.position)
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo:
		var code: int = event.keycode
		if code in [KEY_1, KEY_2, KEY_3, KEY_4]:
			set_tool(code - KEY_0)
			get_viewport().set_input_as_handled()
		elif code == KEY_0:
			set_tool(Tool.NONE)
			get_viewport().set_input_as_handled()
		elif code in [KEY_ENTER, KEY_KP_ENTER] and tool != Tool.NONE and stage != Stage.IDLE:
			_confirm_current()
			get_viewport().set_input_as_handled()


func _click_at_screen(screen: Vector2) -> void:
	if _terrain == null:
		return
	_update_hover(screen)
	if _hover_world == Vector2.INF:
		toast_requested.emit("POINT IS OUTSIDE THE MAP")
		return
	match tool:
		Tool.STRAIGHT, Tool.CURVE:
			_handle_road_click()
		Tool.ROUNDABOUT:
			var plan := plan_roundabout(_hover_world)
			if not bool(plan.get("valid", false)):
				toast_requested.emit(String(plan.get("reason", "CANNOT PLACE ROUNDABOUT")))
				_refresh_preview()
				return
			build_plan(plan)
		Tool.DEMOLISH:
			var plan := plan_demolition(_hover_world)
			if not bool(plan.get("valid", false)):
				toast_requested.emit(String(plan.get("reason", "NO ROAD HERE")))
				_refresh_preview()
				return
			build_plan(plan)


func _handle_road_click() -> void:
	match stage:
		Stage.IDLE:
			_start_world = _hover_world
			stage = Stage.WAIT_END
			_update_hover(_hover_screen)
		Stage.WAIT_END:
			_end_world = _hover_world
			if tool == Tool.CURVE:
				stage = Stage.WAIT_BEND
				_update_hover(_hover_screen)
			else:
				_commit_road(true)
		Stage.WAIT_BEND:
			_commit_road(true)


func _confirm_current() -> void:
	if stage == Stage.WAIT_END:
		_end_world = _hover_world
		if tool == Tool.CURVE:
			stage = Stage.WAIT_BEND
			_update_hover(_hover_screen)
		else:
			_commit_road(true)
	elif stage == Stage.WAIT_BEND:
		_commit_road(true)


func _commit_road(show_errors: bool) -> void:
	var curved := tool == Tool.CURVE and stage == Stage.WAIT_BEND
	var bend := _hover_world if curved else _start_world.lerp(_end_world, 0.5)
	var plan := plan_segment(_start_world, _end_world, bend, road_class, curved)
	if not bool(plan.get("valid", false)):
		if show_errors:
			toast_requested.emit(String(plan.get("reason", "CANNOT BUILD HERE")))
		_refresh_preview()
		return
	build_plan(plan)


func _update_hover(screen: Vector2) -> void:
	_hover_screen = screen
	var world := _pick_world(screen)
	_hover_world = world
	if world == Vector2.INF:
		_renderer.clear_preview()
		_emit_placement()
		return
	_refresh_preview()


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


func _refresh_preview() -> void:
	if not _map_ready or tool == Tool.NONE or _hover_world == Vector2.INF:
		_renderer.clear_preview()
		_emit_placement()
		return
	var parts: Array = []
	var color := PREVIEW_NEUTRAL
	var info := {}
	match tool:
		Tool.STRAIGHT, Tool.CURVE:
			if stage == Stage.IDLE:
				var height := _terrain.get_height_at(_hover_world.x, _hover_world.y)
				parts.append(RoadGeometry.build_marker(Vector3(_hover_world.x, height, _hover_world.y), 1.0, 0.35))
				info = _stage_info("CLICK TO SET A ROAD START")
			elif stage == Stage.WAIT_END:
				var plan := plan_segment(_start_world, _hover_world, _start_world.lerp(_hover_world, 0.5), road_class, false)
				if bool(plan.get("valid", false)):
					color = PREVIEW_VALID
					parts.append_array(RoadGeometry.build_preview_edges(plan["network"], plan["new_edge_ids"], 0.35))
					parts.append_array(RoadGeometry.build_marker(Vector3(plan["start_point"].x, plan["start_height"], plan["start_point"].y), 0.95, 0.45))
					parts.append_array(RoadGeometry.build_marker(Vector3(plan["end_point"].x, plan["end_height"], plan["end_point"].y), 0.95, 0.45))
				else:
					color = PREVIEW_INVALID
					parts.append_array(_fallback_preview(_start_world, _hover_world, road_class))
				info = _plan_info(plan, "CLICK TO SET THE ENDPOINT")
				_current_plan = plan if bool(plan.get("valid", false)) else {}
			elif stage == Stage.WAIT_BEND:
				var plan := plan_segment(_start_world, _end_world, _hover_world, road_class, true)
				if bool(plan.get("valid", false)):
					color = PREVIEW_VALID
					parts.append_array(RoadGeometry.build_preview_edges(plan["network"], plan["new_edge_ids"], 0.35))
					parts.append_array(RoadGeometry.build_marker(Vector3(plan["start_point"].x, plan["start_height"], plan["start_point"].y), 0.95, 0.45))
					parts.append_array(RoadGeometry.build_marker(Vector3(plan["end_point"].x, plan["end_height"], plan["end_point"].y), 0.95, 0.45))
				else:
					color = PREVIEW_INVALID
					parts.append_array(_fallback_preview(_start_world, _end_world, road_class))
				info = _plan_info(plan, "MOVE TO BEND · CLICK TO BUILD")
				_current_plan = plan if bool(plan.get("valid", false)) else {}
		Tool.ROUNDABOUT:
			var plan := plan_roundabout(_hover_world)
			var center: Vector2 = plan.get("start_point", _hover_world)
			var height := _terrain.get_height_at(center.x, center.y)
			color = PREVIEW_VALID if bool(plan.get("valid", false)) else PREVIEW_INVALID
			parts.append(RoadGeometry.build_roundabout_preview(Vector3(center.x, height, center.y), 0.35))
			parts.append(RoadGeometry.build_marker(Vector3(center.x, height, center.y), 1.0, 0.45))
			info = _plan_info(plan, "CLICK TO PLACE THE ROUNDABOUT")
			_current_plan = plan if bool(plan.get("valid", false)) else {}
		Tool.DEMOLISH:
			var plan := plan_demolition(_hover_world)
			if bool(plan.get("valid", false)):
				color = PREVIEW_DEMOLISH
				if bool(plan.get("roundabout", false)):
					parts.append(RoadGeometry.build_roundabout_preview(Vector3(plan["start_point"].x, plan["start_height"], plan["start_point"].y), 0.4))
				elif plan.has("edge_id"):
					parts.append_array(RoadGeometry.build_edge_outline(network, int(plan["edge_id"]), 0.35))
				parts.append(RoadGeometry.build_marker(Vector3(plan["start_point"].x, plan["start_height"], plan["start_point"].y), 0.9, 0.45))
			else:
				color = PREVIEW_INVALID
				var height := _terrain.get_height_at(_hover_world.x, _hover_world.y)
				parts.append(RoadGeometry.build_marker(Vector3(_hover_world.x, height, _hover_world.y), 1.0, 0.35))
			info = _plan_info(plan, "CLICK A ROAD TO DEMOLISH")
			_current_plan = plan if bool(plan.get("valid", false)) else {}
	_renderer.show_preview(parts, color)
	placement_changed.emit(info)


func _stage_info(stage_text: String) -> Dictionary:
	return {
		"tool": tool,
		"stage": stage,
		"mode": _tool_label(),
		"stage_label": stage_text,
		"valid": true,
		"reason": "",
		"length": 0.0,
		"cost": 0,
		"can_cancel": tool != Tool.NONE,
	}


func _plan_info(plan: Dictionary, stage_text: String) -> Dictionary:
	var valid := bool(plan.get("valid", false))
	var reason := ""
	if not valid:
		reason = String(plan.get("reason", "CANNOT BUILD HERE"))
	else:
		reason = "READY" if tool != Tool.DEMOLISH else "CLICK TO DEMOLISH"
	return {
		"tool": tool,
		"stage": stage,
		"mode": _tool_label(),
		"stage_label": stage_text,
		"valid": valid,
		"reason": reason,
		"length": float(plan.get("length", 0.0)),
		"cost": int(plan.get("cost", 0)),
		"can_cancel": tool != Tool.NONE,
	}


func _emit_placement() -> void:
	if tool == Tool.NONE:
		placement_changed.emit({
			"tool": Tool.NONE, "stage": Stage.IDLE, "mode": "OFF", "stage_label": "SELECT A ROAD TOOL",
			"valid": true, "reason": "", "length": 0.0, "cost": 0, "can_cancel": false,
		})
		return
	_renderer.clear_preview()
	placement_changed.emit(_stage_info(_current_stage_label()))


func _current_stage_label() -> String:
	match tool:
		Tool.STRAIGHT, Tool.CURVE:
			match stage:
				Stage.IDLE:
					return "CLICK TO SET A ROAD START"
				Stage.WAIT_END:
					return "CLICK TO SET THE ENDPOINT"
				Stage.WAIT_BEND:
					return "MOVE TO BEND · CLICK TO BUILD"
		Tool.ROUNDABOUT:
			return "CLICK TO PLACE THE ROUNDABOUT"
		Tool.DEMOLISH:
			return "CLICK A ROAD TO DEMOLISH"
	return "SELECT A ROAD TOOL"


func _tool_label() -> String:
	match tool:
		Tool.STRAIGHT:
			return "STRAIGHT"
		Tool.CURVE:
			return "CURVE"
		Tool.ROUNDABOUT:
			return "ROUNDABOUT"
		Tool.DEMOLISH:
			return "DEMOLISH"
	return "OFF"


# ---------------------------------------------------------------------------
# Validation helpers
# ---------------------------------------------------------------------------

func _endpoint_trim(work: RoadNetwork, snap: Dictionary, class_id: int) -> float:
	if String(snap.get("mode", "")) == "roundabout":
		return RoadNetwork.RING_RADIUS + RoadNetwork.RING_ASPHALT_HALF
	var node = snap.get("node")
	if node != null:
		if node.edges.is_empty():
			return RoadNetwork.asphalt_half(class_id)
		return maxf(work.node_trim_radius(node), RoadNetwork.total_half(class_id) + 0.4)
	return RoadNetwork.asphalt_half(class_id)


func _snap_endpoint(work: RoadNetwork, raw: Vector2) -> Dictionary:
	var roundabout := work.find_roundabout_near(raw, 3.2)
	if roundabout != null:
		var distance := raw.distance_to(roundabout.position)
		if distance < RoadNetwork.RING_RADIUS - RoadNetwork.RING_ASPHALT_HALF:
			return {"invalid": true, "reason": "POINT IS ON THE ROUNDABOUT ISLAND"}
		var angle := atan2(raw.y - roundabout.position.y, raw.x - roundabout.position.x)
		for edge_id in roundabout.edges:
			var port := float(roundabout.ports.get(edge_id, INF))
			if is_finite(port) and absf(wrapf(port - angle, -PI, PI)) < 0.24:
				return {"invalid": true, "reason": "ROUNDABOUT PORT IS ALREADY USED"}
		return {
			"mode": "roundabout",
			"node": roundabout,
			"point": RoadNetwork.roundabout_port_point(roundabout, angle),
			"height": roundabout.height,
			"angle": angle,
		}
	var node := work.find_node_near(raw, RoadNetwork.SNAP_RADIUS)
	if node != null:
		return {
			"mode": "node",
			"node": node,
			"point": node.position,
			"height": node.height,
		}
	var hit := work.nearest_edge(raw, RoadNetwork.EDGE_SNAP_RADIUS)
	if not hit.is_empty():
		var edge: RoadNetwork.EdgeData = work.edges[hit["edge_id"]]
		var t: float = hit["t"]
		if t <= 0.06 or t >= 0.94:
			var end_node: RoadNetwork.NodeData = work.nodes[edge.a if t <= 0.06 else edge.b]
			return {"mode": "node", "node": end_node, "point": end_node.position, "height": end_node.height}
		var split_node := work.split_edge(edge.id, t)
		if split_node != null:
			return {
				"mode": "split",
				"node": split_node,
				"point": split_node.position,
				"height": split_node.height,
			}
	var point := Vector2(roundf(raw.x), roundf(raw.y))
	return {
		"mode": "new",
		"point": point,
		"height": _terrain.get_height_at(point.x, point.y),
	}


func _resolve_snap_node(work: RoadNetwork, snap: Dictionary) -> RoadNetwork.NodeData:
	if snap.has("node"):
		return snap["node"]
	var node := work.add_node(snap["point"], snap["height"], false)
	snap["node"] = node
	return node


func _build_curve_path(start: Vector2, control: Vector2, finish: Vector2) -> Dictionary:
	var rough := start.distance_to(control) + control.distance_to(finish)
	var count := clampi(int(ceil(rough / 1.8)), 8, 190)
	var points := PackedVector2Array()
	var ts := PackedFloat32Array()
	points.resize(count + 1)
	ts.resize(count + 1)
	var length := 0.0
	var previous := start
	for i in count + 1:
		var t := float(i) / float(count)
		var point := RoadNetwork.bezier_point(start, control, finish, t)
		points[i] = point
		ts[i] = t
		if i > 0:
			length += previous.distance_to(point)
		previous = point
	return {"points": points, "ts": ts, "length": length}


func _validate_bounds_and_ground(path: Dictionary, class_id: int, start_height: float, end_height: float) -> String:
	var half_total := RoadNetwork.total_half(class_id)
	var half_width := float(_map_width) * 0.5
	var half_height := float(_map_height) * 0.5
	var points: PackedVector2Array = path["points"]
	var ts: PackedFloat32Array = path["ts"]
	for i in points.size():
		var point := points[i]
		var tangent := (points[mini(i + 1, points.size() - 1)] - points[maxi(i - 1, 0)]).normalized()
		var side := Vector2(-tangent.y, tangent.x)
		if absf(point.x) + half_total > half_width - 0.5 or absf(point.y) + half_total > half_height - 0.5:
			return "ROAD IS OUTSIDE THE MAP"
		if building_road_check.is_valid() and bool(building_road_check.call(point, half_total + 0.35)):
			return "ROAD CROSSES A BUILDING"
		var target := lerpf(start_height, end_height, ts[i])
		var center_height := _terrain.get_height_at(point.x, point.y)
		if absf(center_height - target) > MAX_TERRAIN_DELTA:
			return "GROUND IS TOO ROUGH FOR THIS ROAD"
		for offset: float in [-half_total, 0.0, half_total]:
			var sample: Vector2 = point + side * offset
			if _terrain.get_height_at(sample.x, sample.y) < _terrain.water_level + WATER_MARGIN:
				return "ROAD WOULD ENTER THE WATER"
	return ""


func _find_crossings(work: RoadNetwork, path: Dictionary, start_point: Vector2, end_point: Vector2) -> Dictionary:
	var points: PackedVector2Array = path["points"]
	var ts: PackedFloat32Array = path["ts"]
	var length: float = path["length"]
	var result: Array = []
	var used_edges: Dictionary = {}
	var new_bbox := _bbox(points).grow(0.5)
	for edge_id in work.edges:
		var edge: RoadNetwork.EdgeData = work.edges[edge_id]
		if edge.points.size() < 2:
			continue
		if not _bbox(edge.points).grow(0.5).intersects(new_bbox):
			continue
		for i in points.size() - 1:
			var a := points[i]
			var b := points[i + 1]
			for j in edge.points.size() - 1:
				var c := edge.points[j]
				var d := edge.points[j + 1]
				var hit := _segment_hit(a, b, c, d)
				if hit.is_empty():
					continue
				var t_new := lerpf(ts[i], ts[i + 1], float(hit["t"]))
				var t_edge := lerpf(edge.sample_t[j], edge.sample_t[j + 1], float(hit["u"]))
				var crossing_point: Vector2 = hit["point"]
				if t_new <= 0.01 or t_new >= 0.99:
					continue
				if crossing_point.distance_to(start_point) < 5.0 or crossing_point.distance_to(end_point) < 5.0:
					continue
				if t_edge <= 0.015 or t_edge >= 0.985:
					continue
				var new_direction := (b - a).normalized()
				var old_direction := (d - c).normalized()
				if absf(new_direction.dot(old_direction)) > 0.985:
					return {"invalid": true, "reason": "ROADS CROSS AT TOO SHALLOW AN ANGLE"}
				if used_edges.has(edge_id):
					return {"invalid": true, "reason": "TOO MANY CROSSINGS ON ONE ROAD"}
				used_edges[edge_id] = true
				result.append({
					"edge_id": edge_id,
					"t_new": t_new,
					"t_edge": t_edge,
					"point": crossing_point,
				})
				if result.size() > MAX_CROSSINGS:
					return {"invalid": true, "reason": "TOO MANY ROAD CROSSINGS"}
	if length < 1.0:
		return {"invalid": true, "reason": "ROAD IS TOO SHORT"}
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["t_new"]) < float(b["t_new"]))
	return {"list": result}


func _validate_overlaps(work: RoadNetwork, path: Dictionary, class_id: int, start_point: Vector2, end_point: Vector2, crossings: Array) -> String:
	var points: PackedVector2Array = path["points"]
	var half_new := RoadNetwork.total_half(class_id)
	var skip_points: Array[Vector2] = [start_point, end_point]
	for crossing in crossings:
		skip_points.append(crossing["point"])
	var new_bbox := _bbox(points)
	for edge_id in work.edges:
		var edge: RoadNetwork.EdgeData = work.edges[edge_id]
		var threshold := half_new + RoadNetwork.total_half(edge.road_class)
		if not _bbox(edge.points).grow(threshold + 0.5).intersects(new_bbox):
			continue
		for i in points.size():
			var point := points[i]
			if _near_any(point, skip_points, half_new + RoadNetwork.total_half(edge.road_class) + JUNCTION_CLEARANCE):
				continue
			if _distance_to_polyline(point, edge.points) < threshold:
				return "ROAD IS TOO CLOSE TO AN EXISTING ROAD"
	return ""


func _validate_other_nodes(work: RoadNetwork, path: Dictionary, class_id: int, start_point: Vector2, end_point: Vector2, crossings: Array, start_node_id: int, end_node_id: int) -> String:
	var points: PackedVector2Array = path["points"]
	var half_new := RoadNetwork.total_half(class_id)
	var skip_points: Array[Vector2] = [start_point, end_point]
	for crossing in crossings:
		skip_points.append(crossing["point"])
	for node_id in work.nodes:
		var node: RoadNetwork.NodeData = work.nodes[node_id]
		if node.id == start_node_id or node.id == end_node_id:
			continue
		var node_position := node.position
		if _near_any(node_position, skip_points, 1.0):
			continue
		if node.roundabout:
			var clearance := half_new + RoadNetwork.roundabout_outer_sidewalk() + 1.0
			if _distance_to_polyline(node_position, points) < clearance:
				return "ROAD IS TOO CLOSE TO A ROUNDABOUT"
		else:
			var degree := node.edges.size()
			if degree <= 1:
				continue
			var clearance := half_new + work.node_trim_radius(node) + 1.0
			if _distance_to_polyline(node_position, points) < clearance:
				return "ROAD IS TOO CLOSE TO A JUNCTION"
	return ""


func _fallback_preview(start: Vector2, finish: Vector2, class_id: int) -> Array:
	var temp := RoadNetwork.new()
	var middle := start.lerp(finish, 0.5)
	var height := _terrain.get_height_at(middle.x, middle.y) if _terrain != null else 0.0
	var a := temp.add_node(start, height, false)
	var b := temp.add_node(finish, height, false)
	var edge := temp.add_edge(a.id, b.id, class_id, middle)
	if edge == null:
		return []
	return RoadGeometry.build_preview_edges(temp, [edge.id], 0.35)


# ---------------------------------------------------------------------------
# Terrain and world integration
# ---------------------------------------------------------------------------

## Regrades the terrain with the road strokes plus any building pads. Building
## placement calls this after a change so road and building edits share one
## deterministic grading pass.
func regrade_world() -> void:
	_apply_terrain_grading()


func _apply_terrain_grading() -> void:
	if _terrain == null:
		return
	var strokes := _build_strokes()
	if grading_extra_provider.is_valid():
		strokes.append_array(grading_extra_provider.call())
	_terrain.regrade_from_base(strokes)
	terrain_reshaped.emit()


func _build_strokes() -> Array:
	var discs: Array = []
	var paths: Array = []
	for node_id in network.nodes:
		var node: RoadNetwork.NodeData = network.nodes[node_id]
		if node.roundabout:
			discs.append({
				"kind": "disc",
				"center": node.position,
				"height": node.height,
				"radius": RoadNetwork.roundabout_outer_sidewalk() + 0.4,
				"blend": SHOULDER_BLEND,
			})
		elif node.edges.size() == 1:
			var edge: RoadNetwork.EdgeData = network.edges[node.edges[0]]
			discs.append({
				"kind": "disc",
				"center": node.position,
				"height": node.height,
				"radius": RoadNetwork.total_half(edge.road_class) + 0.5,
				"blend": SHOULDER_BLEND,
			})
		elif node.edges.size() >= 2:
			discs.append({
				"kind": "disc",
				"center": node.position,
				"height": node.height,
				"radius": network.node_trim_radius(node) + 0.5,
				"blend": SHOULDER_BLEND,
			})
	for edge_id in network.edges:
		var edge: RoadNetwork.EdgeData = network.edges[edge_id]
		var points := PackedVector2Array()
		var heights := PackedFloat32Array()
		for i in edge.points.size():
			points.append(edge.points[i])
			heights.append(network.edge_height(edge, edge.sample_t[i]))
		paths.append({
			"kind": "path",
			"points": points,
			"heights": heights,
			"half": RoadNetwork.total_half(edge.road_class) + 0.3,
			"blend": SHOULDER_BLEND,
		})
	# Junction discs go first; the road corridors are applied second and
	# therefore win underneath the actual ribbon.
	discs.append_array(paths)
	return discs


func _apply_props_mask() -> void:
	if _props == null:
		return
	var blocked: Dictionary = {}
	for edge_id in network.edges:
		var edge: RoadNetwork.EdgeData = network.edges[edge_id]
		var radius := RoadNetwork.total_half(edge.road_class) + SHOULDER_BLEND + 0.5
		for i in edge.points.size() - 1:
			var a := edge.points[i]
			var b := edge.points[i + 1]
			var steps := maxi(1, int(ceil(a.distance_to(b) / 1.5)))
			for s in steps + 1:
				var point := a.lerp(b, float(s) / float(steps))
				_mark_cells(blocked, point, radius)
	for node_id in network.nodes:
		var node: RoadNetwork.NodeData = network.nodes[node_id]
		var radius := RoadNetwork.roundabout_outer_sidewalk() + 2.0 if node.roundabout else network.node_trim_radius(node) + SHOULDER_BLEND + 1.0
		if radius > 0.5:
			_mark_cells(blocked, node.position, radius)
	_props.set_road_blocked(blocked)


func _mark_cells(blocked: Dictionary, point: Vector2, radius: float) -> void:
	var cell := 2.0
	var min_x := floori((point.x - radius) / cell)
	var max_x := floori((point.x + radius) / cell)
	var min_z := floori((point.y - radius) / cell)
	var max_z := floori((point.y + radius) / cell)
	for z in range(min_z, max_z + 1):
		for x in range(min_x, max_x + 1):
			blocked[Vector2i(x, z)] = true


func update_visibility(chunks: Array[Vector2i] = []) -> void:
	if not _map_ready:
		return
	var list := chunks
	if list.is_empty() and _terrain != null:
		list = _terrain.get_loaded_chunk_coords()
	_renderer.update_visibility(list)


func _emit_stats() -> void:
	var stats := network.network_stats()
	stats["roundabout_cost"] = int(stats["roundabouts"]) * ROUNDABOUT_COST
	stats["total_cost"] = int(stats["cost"]) + int(stats["roundabout_cost"])
	network_changed.emit(stats)


func _invalid(reason: String) -> Dictionary:
	return {"valid": false, "reason": reason}


func _format_cost(value: int) -> String:
	var text := str(absi(value))
	var result := ""
	while text.length() > 3:
		result = "," + text.substr(text.length() - 3) + result
		text = text.substr(0, text.length() - 3)
	return ("-" if value < 0 else "") + text + result


# ---------------------------------------------------------------------------
# Small geometry helpers
# ---------------------------------------------------------------------------

func _segment_hit(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> Dictionary:
	var r := b - a
	var s := d - c
	var denominator := r.cross(s)
	if absf(denominator) < 0.000001:
		return {}
	var difference := c - a
	var t := difference.cross(s) / denominator
	var u := difference.cross(r) / denominator
	if t < 0.0 or t > 1.0 or u < 0.0 or u > 1.0:
		return {}
	return {"t": t, "u": u, "point": a + r * t}


func _distance_to_polyline(point: Vector2, polyline: PackedVector2Array) -> float:
	var best := INF
	for i in polyline.size() - 1:
		var closest := Geometry2D.get_closest_point_to_segment(point, polyline[i], polyline[i + 1])
		best = minf(best, point.distance_to(closest))
	return best


func _near_any(point: Vector2, others: Array[Vector2], radius: float) -> bool:
	for other in others:
		if point.distance_to(other) <= radius:
			return true
	return false


func _bbox(points: PackedVector2Array) -> Rect2:
	if points.is_empty():
		return Rect2()
	var minimum := points[0]
	var maximum := points[0]
	for point in points:
		minimum = Vector2(minf(minimum.x, point.x), minf(minimum.y, point.y))
		maximum = Vector2(maxf(maximum.x, point.x), maxf(maximum.y, point.y))
	return Rect2(minimum, maximum - minimum)
