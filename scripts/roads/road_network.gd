class_name RoadNetwork
extends RefCounted
## Pure road data: nodes, quadratic Bezier edges and roundabouts.
##
## The network owns no nodes, meshes or materials. The planner and the
## renderer read it; the terrain grading and the road meshes are built from
## the same data. Every edge stores a cached polyline, so repeated distance
## queries and geometry builds do not re-evaluate the curve.

const CLASS_STREET := 0
const CLASS_AVENUE := 1
const CLASS_NAMES := ["Street", "Avenue"]
const ASPHALT_HALF := [3.0, 4.5]
const SIDEWALK_WIDTH := 1.25
const CURB_HEIGHT := 0.14
const COST_PER_METRE := [16, 30]
const RING_RADIUS := 6.5
const RING_ASPHALT_HALF := 3.5
const RING_SIDEWALK := 1.25
const SNAP_RADIUS := 3.5
const EDGE_SNAP_RADIUS := 2.6
const MIN_ROAD_LENGTH := 3.0

const PORT_NONE := INF


class NodeData:
	var id := -1
	var position := Vector2.ZERO
	var height := 0.0
	var roundabout := false
	var edges: Array[int] = []
	var ports: Dictionary = {}


class EdgeData:
	var id := -1
	var a := -1
	var b := -1
	var road_class := CLASS_STREET
	var control := Vector2.ZERO
	var points := PackedVector2Array()
	var sample_t := PackedFloat32Array()
	var length := 0.0


var nodes: Dictionary = {}
var edges: Dictionary = {}
var _next_node := 1
var _next_edge := 1


static func asphalt_half(road_class: int) -> float:
	return float(ASPHALT_HALF[clampi(road_class, 0, ASPHALT_HALF.size() - 1)])


static func total_half(road_class: int) -> float:
	return asphalt_half(road_class) + SIDEWALK_WIDTH


static func cost_per_metre(road_class: int) -> int:
	return int(COST_PER_METRE[clampi(road_class, 0, COST_PER_METRE.size() - 1)])


static func class_name_for(road_class: int) -> String:
	return CLASS_NAMES[clampi(road_class, 0, CLASS_NAMES.size() - 1)]


static func bezier_point(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return u * u * p0 + 2.0 * u * t * p1 + t * t * p2


static func bezier_tangent(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var tangent := 2.0 * (1.0 - t) * (p1 - p0) + 2.0 * t * (p2 - p1)
	if tangent.length_squared() < 0.000001:
		tangent = p2 - p0
	return tangent.normalized()


## Returns the control points of the part of the quadratic curve between t0
## and t1. The De Casteljau construction keeps the curve exactly on the same
## path, so splitting an existing road never changes its shape.
static func bezier_segment(p0: Vector2, p1: Vector2, p2: Vector2, t0: float, t1: float) -> Array:
	t0 = clampf(t0, 0.0, 1.0)
	t1 = clampf(t1, 0.0, 1.0)
	var a0 := p0.lerp(p1, t1)
	var b0 := p1.lerp(p2, t1)
	var c0 := a0.lerp(b0, t1)
	if t1 <= 0.000001:
		return [p0, p0, p0]
	var u := t0 / t1
	var a1 := p0.lerp(a0, u)
	var b1 := a0.lerp(c0, u)
	var c1 := a1.lerp(b1, u)
	return [c1, b1, c0]


static func roundabout_port_point(node: NodeData, angle: float) -> Vector2:
	return node.position + Vector2(cos(angle), sin(angle)) * (RING_RADIUS + RING_ASPHALT_HALF)


static func roundabout_outer_sidewalk() -> float:
	return RING_RADIUS + RING_ASPHALT_HALF + RING_SIDEWALK


static func clamp_control(start: Vector2, end: Vector2, bend: Vector2) -> Vector2:
	## A control point that is too far to the side makes a loop, not a road.
	var chord := end - start
	var length := chord.length()
	if length < 0.01:
		return start.lerp(end, 0.5)
	var midpoint := start.lerp(end, 0.5)
	var offset := bend - midpoint
	var limit := length * 0.48
	var tangent := chord / length
	var normal := Vector2(-tangent.y, tangent.x)
	var along := offset.dot(tangent)
	var sideways := clampf(offset.dot(normal), -limit, limit)
	along = clampf(along, -limit * 0.5, limit * 0.5)
	return midpoint + tangent * along + normal * sideways


func clear() -> void:
	nodes.clear()
	edges.clear()
	_next_node = 1
	_next_edge = 1


func add_node(position: Vector2, height: float, roundabout := false) -> NodeData:
	var node := NodeData.new()
	node.id = _next_node
	_next_node += 1
	node.position = position
	node.height = height
	node.roundabout = roundabout
	nodes[node.id] = node
	return node


func _add_node_with_id(id: int, position: Vector2, height: float, roundabout: bool) -> NodeData:
	var node := NodeData.new()
	node.id = id
	node.position = position
	node.height = height
	node.roundabout = roundabout
	nodes[id] = node
	_next_node = maxi(_next_node, id + 1)
	return node


func add_edge(a: int, b: int, road_class: int, control: Vector2, port_a := PORT_NONE, port_b := PORT_NONE) -> EdgeData:
	if not nodes.has(a) or not nodes.has(b):
		return null
	var node_a: NodeData = nodes[a]
	var node_b: NodeData = nodes[b]
	if node_a.roundabout and not is_finite(port_a):
		return null
	if node_b.roundabout and not is_finite(port_b):
		return null
	var edge := EdgeData.new()
	edge.id = _next_edge
	_next_edge += 1
	edge.a = a
	edge.b = b
	edge.road_class = clampi(road_class, 0, CLASS_NAMES.size() - 1)
	edge.control = control
	edge.points = PackedVector2Array()
	edge.sample_t = PackedFloat32Array()
	edges[edge.id] = edge
	node_a.edges.append(edge.id)
	node_b.edges.append(edge.id)
	if node_a.roundabout:
		node_a.ports[edge.id] = wrapf(port_a, 0.0, TAU)
	if node_b.roundabout:
		node_b.ports[edge.id] = wrapf(port_b, 0.0, TAU)
	_rebuild_edge(edge)
	return edge


func _add_edge_with_id(id: int, a: int, b: int, road_class: int, control: Vector2, port_a := PORT_NONE, port_b := PORT_NONE) -> EdgeData:
	if not nodes.has(a) or not nodes.has(b):
		return null
	var node_a: NodeData = nodes[a]
	var node_b: NodeData = nodes[b]
	var edge := EdgeData.new()
	edge.id = id
	edge.a = a
	edge.b = b
	edge.road_class = clampi(road_class, 0, CLASS_NAMES.size() - 1)
	edge.control = control
	edges[id] = edge
	node_a.edges.append(id)
	node_b.edges.append(id)
	if node_a.roundabout and is_finite(port_a):
		node_a.ports[id] = wrapf(port_a, 0.0, TAU)
	if node_b.roundabout and is_finite(port_b):
		node_b.ports[id] = wrapf(port_b, 0.0, TAU)
	_next_edge = maxi(_next_edge, id + 1)
	_rebuild_edge(edge)
	return edge


func edge_endpoint(edge: EdgeData, at_a: bool) -> Vector2:
	var node: NodeData = nodes[edge.a if at_a else edge.b]
	if node.roundabout:
		var angle := float(node.ports.get(edge.id, 0.0))
		return roundabout_port_point(node, angle)
	return node.position


func edge_port_angle(edge: EdgeData, node_id: int) -> float:
	var node: NodeData = nodes.get(node_id)
	if node == null or not node.roundabout:
		return PORT_NONE
	return float(node.ports.get(edge.id, PORT_NONE))


func edge_height(edge: EdgeData, t: float) -> float:
	var node_a: NodeData = nodes[edge.a]
	var node_b: NodeData = nodes[edge.b]
	return lerpf(node_a.height, node_b.height, clampf(t, 0.0, 1.0))


func edge_center(edge: EdgeData, t: float) -> Vector2:
	return bezier_point(edge_endpoint(edge, true), edge.control, edge_endpoint(edge, false), t)


func edge_center_3d(edge: EdgeData, t: float) -> Vector3:
	var point := edge_center(edge, t)
	return Vector3(point.x, edge_height(edge, t), point.y)


func edge_tangent(edge: EdgeData, t: float) -> Vector2:
	return bezier_tangent(edge_endpoint(edge, true), edge.control, edge_endpoint(edge, false), t)


func edge_3d_points(edge: EdgeData) -> PackedVector3Array:
	var result := PackedVector3Array()
	result.resize(edge.points.size())
	for i in edge.points.size():
		var point := edge.points[i]
		result[i] = Vector3(point.x, edge_height(edge, edge.sample_t[i]), point.y)
	return result


func node_degree(node: NodeData) -> int:
	return node.edges.size()


func node_trim_radius(node: NodeData) -> float:
	if node.roundabout or node.edges.is_empty():
		return 0.0
	var largest := 0.0
	for edge_id in node.edges:
		var edge: EdgeData = edges.get(edge_id)
		if edge != null:
			largest = maxf(largest, total_half(edge.road_class))
	return largest + 0.4


func edge_trim(edge: EdgeData) -> Vector2:
	var node_a: NodeData = nodes[edge.a]
	var node_b: NodeData = nodes[edge.b]
	var trim_a := 0.0
	var trim_b := 0.0
	if not node_a.roundabout and node_a.edges.size() > 1:
		trim_a = node_trim_radius(node_a)
	if not node_b.roundabout and node_b.edges.size() > 1:
		trim_b = node_trim_radius(node_b)
	return Vector2(trim_a, trim_b)


func node_kind(node: NodeData) -> String:
	if node.roundabout:
		return "roundabout"
	var degree := node.edges.size()
	if degree <= 1:
		return "end"
	if degree == 2:
		var directions: Array[Vector2] = []
		for edge_id in node.edges:
			var edge: EdgeData = edges[edge_id]
			var direction := edge_tangent(edge, 0.0) if edge.a == node.id else -edge_tangent(edge, 1.0)
			directions.append(direction)
		if directions.size() == 2 and directions[0].dot(directions[1]) < -0.92:
			return "through"
		return "bend"
	if degree == 3:
		return "T"
	if degree == 4:
		return "cross"
	return "multi"


func _rebuild_edge(edge: EdgeData) -> void:
	var p0 := edge_endpoint(edge, true)
	var p2 := edge_endpoint(edge, false)
	var p1 := edge.control
	var rough := p0.distance_to(p2) + p0.distance_to(p1) * 0.5 + p1.distance_to(p2) * 0.5
	var count := clampi(int(ceil(rough / 1.6)), 10, 220)
	var points := PackedVector2Array()
	var sample_t := PackedFloat32Array()
	points.resize(count + 1)
	sample_t.resize(count + 1)
	var total := 0.0
	var previous := p0
	for i in count + 1:
		var t := float(i) / float(count)
		var point := bezier_point(p0, p1, p2, t)
		points[i] = point
		sample_t[i] = t
		if i > 0:
			total += previous.distance_to(point)
		previous = point
	edge.points = points
	edge.sample_t = sample_t
	edge.length = total


func _detach_edge(edge_id: int) -> void:
	if not edges.has(edge_id):
		return
	var edge: EdgeData = edges[edge_id]
	var node_a: NodeData = nodes.get(edge.a)
	var node_b: NodeData = nodes.get(edge.b)
	if node_a != null:
		node_a.edges.erase(edge_id)
		if node_a.roundabout:
			node_a.ports.erase(edge_id)
	if node_b != null:
		node_b.edges.erase(edge_id)
		if node_b.roundabout:
			node_b.ports.erase(edge_id)
	edges.erase(edge_id)


func remove_edge(edge_id: int) -> void:
	if not edges.has(edge_id):
		return
	var edge: EdgeData = edges[edge_id]
	var a := edge.a
	var b := edge.b
	_detach_edge(edge_id)
	_cleanup_node(a)
	_cleanup_node(b)


func remove_node(node_id: int) -> void:
	if not nodes.has(node_id):
		return
	var node: NodeData = nodes[node_id]
	var copy := node.edges.duplicate()
	for edge_id in copy:
		_detach_edge(edge_id)
	nodes.erase(node_id)


func _cleanup_node(node_id: int) -> void:
	var node: NodeData = nodes.get(node_id)
	if node == null:
		return
	if node.edges.is_empty() and not node.roundabout:
		nodes.erase(node_id)


func remove_orphans() -> void:
	var remove: Array[int] = []
	for node_id in nodes:
		var node: NodeData = nodes[node_id]
		if node.edges.is_empty() and not node.roundabout:
			remove.append(node_id)
	for node_id in remove:
		nodes.erase(node_id)


func find_node_near(position: Vector2, radius := SNAP_RADIUS) -> NodeData:
	var best: NodeData = null
	var best_distance := radius
	for node_id in nodes:
		var node: NodeData = nodes[node_id]
		var distance := node.position.distance_to(position)
		if distance <= best_distance:
			best_distance = distance
			best = node
	return best


func find_roundabout_near(position: Vector2, extra_radius := 3.2) -> NodeData:
	var best: NodeData = null
	var best_distance := INF
	for node_id in nodes:
		var node: NodeData = nodes[node_id]
		if not node.roundabout:
			continue
		var distance := node.position.distance_to(position)
		if distance <= roundabout_outer_sidewalk() + extra_radius and distance < best_distance:
			best_distance = distance
			best = node
	return best


func nearest_edge(position: Vector2, max_distance := 4.0) -> Dictionary:
	var best_distance := max_distance
	var best := {}
	for edge_id in edges:
		var edge: EdgeData = edges[edge_id]
		if edge.points.size() < 2:
			continue
		for i in edge.points.size() - 1:
			var a := edge.points[i]
			var b := edge.points[i + 1]
			var closest := Geometry2D.get_closest_point_to_segment(position, a, b)
			var distance := position.distance_to(closest)
			if distance < best_distance:
				best_distance = distance
				var segment_vector := b - a
				var t := 0.0
				if segment_vector.length_squared() > 0.000001:
					t = (closest - a).dot(segment_vector) / segment_vector.length_squared()
				var sample_start := edge.sample_t[i]
				var sample_end := edge.sample_t[i + 1]
				best = {
					"edge_id": edge_id,
					"point": closest,
					"distance": distance,
					"t": lerpf(sample_start, sample_end, clampf(t, 0.0, 1.0)),
					"road_class": edge.road_class,
				}
	return best



func split_edge(edge_id: int, t: float) -> NodeData:
	if not edges.has(edge_id):
		return null
	var edge: EdgeData = edges[edge_id]
	t = clampf(t, 0.02, 0.98)
	var p0 := edge_endpoint(edge, true)
	var p2 := edge_endpoint(edge, false)
	var p1 := edge.control
	var midpoint := bezier_point(p0, p1, p2, t)
	var height := edge_height(edge, t)
	var port_a := edge_port_angle(edge, edge.a)
	var port_b := edge_port_angle(edge, edge.b)
	var class_id := edge.road_class
	var pieces := bezier_segment(p0, p1, p2, 0.0, t)
	var pieces_b := bezier_segment(p0, p1, p2, t, 1.0)
	var a := edge.a
	var b := edge.b
	var first_control: Vector2 = pieces[1]
	var second_control: Vector2 = pieces_b[1]
	_detach_edge(edge_id)
	var middle := add_node(midpoint, height)
	add_edge(a, middle.id, class_id, first_control, port_a, PORT_NONE)
	add_edge(middle.id, b, class_id, second_control, PORT_NONE, port_b)
	return middle


func network_stats() -> Dictionary:
	var length := 0.0
	var cost := 0
	for edge_id in edges:
		var edge: EdgeData = edges[edge_id]
		length += edge.length
		cost += int(round(edge.length * cost_per_metre(edge.road_class)))
	var stats := {
		"edges": edges.size(),
		"nodes": nodes.size(),
		"length": length,
		"cost": cost,
		"ends": 0,
		"bends": 0,
		"through": 0,
		"T": 0,
		"cross": 0,
		"multi": 0,
		"roundabouts": 0,
	}
	for node_id in nodes:
		var node: NodeData = nodes[node_id]
		var kind := node_kind(node)
		match kind:
			"end":
				stats["ends"] = int(stats["ends"]) + 1
			"bend":
				stats["bends"] = int(stats["bends"]) + 1
			"through":
				stats["through"] = int(stats["through"]) + 1
			"T":
				stats["T"] = int(stats["T"]) + 1
			"cross":
				stats["cross"] = int(stats["cross"]) + 1
			"multi":
				stats["multi"] = int(stats["multi"]) + 1
			"roundabout":
				stats["roundabouts"] = int(stats["roundabouts"]) + 1
	stats["junctions"] = int(stats["T"]) + int(stats["cross"]) + int(stats["multi"])
	return stats


func duplicate_network() -> RoadNetwork:
	var copy := RoadNetwork.new()
	copy._next_node = _next_node
	copy._next_edge = _next_edge
	for node_id in nodes:
		var node: NodeData = nodes[node_id]
		copy._add_node_with_id(node.id, node.position, node.height, node.roundabout)
	for edge_id in edges:
		var edge: EdgeData = edges[edge_id]
		copy._add_edge_with_id(
			edge.id, edge.a, edge.b, edge.road_class, edge.control,
			edge_port_angle(edge, edge.a), edge_port_angle(edge, edge.b)
		)
	return copy


func to_dict() -> Dictionary:
	var node_list: Array = []
	for node_id in nodes:
		var node: NodeData = nodes[node_id]
		var ports := {}
		for edge_id in node.ports:
			ports[str(edge_id)] = float(node.ports[edge_id])
		node_list.append({
			"id": node.id,
			"x": node.position.x,
			"z": node.position.y,
			"height": node.height,
			"roundabout": node.roundabout,
			"ports": ports,
		})
	var edge_list: Array = []
	for edge_id in edges:
		var edge: EdgeData = edges[edge_id]
		edge_list.append({
			"id": edge.id,
			"a": edge.a,
			"b": edge.b,
			"class": edge.road_class,
			"cx": edge.control.x,
			"cz": edge.control.y,
		})
	return {"version": 1, "nodes": node_list, "edges": edge_list}


## Returns an empty string for a valid network dictionary. Any malformed or
## incomplete entry returns a reason; nothing is skipped or repaired.
static func validate_dict(data: Variant) -> String:
	if not data is Dictionary:
		return "network is not an object"
	if not _is_integral(data.get("version")) or int(data.get("version")) != 1:
		return "network version is not supported"
	var node_list = data.get("nodes")
	var edge_list = data.get("edges")
	if not node_list is Array or not edge_list is Array:
		return "network nodes or edges are missing"
	var node_ids: Dictionary = {}
	for entry in node_list:
		if not entry is Dictionary:
			return "node entry is not an object"
		if not _is_integral(entry.get("id")) or int(entry.get("id")) <= 0:
			return "node id is invalid"
		var node_id := int(entry.get("id"))
		if node_ids.has(node_id):
			return "duplicate node id %d" % node_id
		if not _is_number(entry.get("x")) or not _is_number(entry.get("z")) or not _is_number(entry.get("height")):
			return "node %d has invalid coordinates" % node_id
		if not entry.get("roundabout") is bool:
			return "node %d has no roundabout flag" % node_id
		var ports = entry.get("ports", {})
		if not ports is Dictionary:
			return "node %d ports are invalid" % node_id
		if not bool(entry.get("roundabout")) and not ports.is_empty():
			return "node %d has ports but is not a roundabout" % node_id
		for key in ports:
			if not key is String or not String(key).is_valid_int():
				return "node %d has an invalid port key" % node_id
			if int(String(key)) <= 0 or not _is_number(ports[key]):
				return "node %d has an invalid port" % node_id
		node_ids[node_id] = true
	var edge_ids: Dictionary = {}
	var connected_nodes: Dictionary = {}
	for entry in edge_list:
		if not entry is Dictionary:
			return "edge entry is not an object"
		if not _is_integral(entry.get("id")) or int(entry.get("id")) <= 0:
			return "edge id is invalid"
		var edge_id := int(entry.get("id"))
		if edge_ids.has(edge_id):
			return "duplicate edge id %d" % edge_id
		if not _is_integral(entry.get("a")) or not _is_integral(entry.get("b")):
			return "edge %d endpoints are invalid" % edge_id
		var a := int(entry.get("a"))
		var b := int(entry.get("b"))
		if not node_ids.has(a) or not node_ids.has(b):
			return "edge %d references a missing node" % edge_id
		if a == b:
			return "edge %d connects a node to itself" % edge_id
		if not _is_integral(entry.get("class")) or int(entry.get("class")) < 0 or int(entry.get("class")) >= CLASS_NAMES.size():
			return "edge %d has an invalid class" % edge_id
		if not _is_number(entry.get("cx")) or not _is_number(entry.get("cz")):
			return "edge %d control point is invalid" % edge_id
		edge_ids[edge_id] = true
		connected_nodes[a] = true
		connected_nodes[b] = true
	for entry in node_list:
		var node_id := int(entry.get("id"))
		if not connected_nodes.has(node_id) and not bool(entry.get("roundabout")):
			return "node %d is not connected to any road" % node_id
	for entry in node_list:
		var node_id := int(entry.get("id"))
		var roundabout := bool(entry.get("roundabout"))
		var ports: Dictionary = entry.get("ports", {})
		var used_ports: Dictionary = {}
		for key in ports:
			var edge_id := int(String(key))
			if not edge_ids.has(edge_id):
				return "node %d port references a missing edge" % node_id
			var touches := false
			for edge_entry in edge_list:
				if int(edge_entry.get("id")) == edge_id:
					touches = int(edge_entry.get("a")) == node_id or int(edge_entry.get("b")) == node_id
					break
			if not touches:
				return "node %d port references an unrelated edge" % node_id
			used_ports[edge_id] = true
		if roundabout:
			for edge_entry in edge_list:
				var edge_id := int(edge_entry.get("id"))
				if (int(edge_entry.get("a")) == node_id or int(edge_entry.get("b")) == node_id) and not used_ports.has(edge_id):
					return "roundabout %d has an edge without a port" % node_id
	return ""


static func _is_number(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	return is_finite(float(value))


static func _is_integral(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and is_equal_approx(number, roundf(number))


func from_dict(data: Dictionary) -> bool:
	clear()
	if validate_dict(data) != "":
		return false
	var node_list: Array = data["nodes"]
	var edge_list: Array = data["edges"]
	var port_map: Dictionary = {}
	for entry in node_list:
		var node_id := int(entry["id"])
		_add_node_with_id(node_id, Vector2(float(entry["x"]), float(entry["z"])), float(entry["height"]), bool(entry["roundabout"]))
		var ports: Dictionary = entry.get("ports", {})
		for key in ports:
			if not port_map.has(node_id):
				port_map[node_id] = {}
			port_map[node_id][int(String(key))] = float(ports[key])
	for entry in edge_list:
		var edge_id := int(entry["id"])
		var a := int(entry["a"])
		var b := int(entry["b"])
		var port_a := float(port_map.get(a, {}).get(edge_id, PORT_NONE))
		var port_b := float(port_map.get(b, {}).get(edge_id, PORT_NONE))
		if _add_edge_with_id(edge_id, a, b, int(entry["class"]), Vector2(float(entry["cx"]), float(entry["cz"])), port_a, port_b) == null:
			clear()
			return false
	for edge_id in edges:
		_rebuild_edge(edges[edge_id])
	return true
