class_name BuildingNetwork
extends RefCounted
## Pure building data: instances, footprints, access state and strict
## save-file parsing. No scene nodes and no meshes live here.

const ACCESS_MAX_DISTANCE := 9.0
const ENTRANCE_OFFSET := 0.55
const MIN_GAP := 0.35


class Instance:
	var id := 0
	var type_id := ""
	var definition: Dictionary = {}
	var center := Vector2.ZERO
	var rotation := 0
	var width := 0.0
	var depth := 0.0
	var pad_height := 0.0
	var foundation_depth := 0.4
	var access := false
	var access_point := Vector2.ZERO
	var access_edge_id := -1
	var access_distance := 0.0

	func corners() -> PackedVector2Array:
		return BuildingNetwork.corners_for(center, rotation, width, depth)

	func front_vector() -> Vector2:
		var angle := deg_to_rad(float(rotation))
		return Vector2(sin(angle), cos(angle)).normalized()

	func entrance_point() -> Vector2:
		return center + front_vector() * (depth * 0.5 + ENTRANCE_OFFSET)

	func contains(point: Vector2) -> bool:
		return BuildingNetwork.obb_contains(center, rotation, width, depth, point)

	func refresh_access(road_network: RoadNetwork) -> void:
		access = false
		access_edge_id = -1
		access_distance = 0.0
		if road_network == null:
			return
		var entrance := entrance_point()
		var front := front_vector()
		var hit := road_network.nearest_edge(entrance, ACCESS_MAX_DISTANCE)
		if hit.is_empty():
			return
		var point: Vector2 = hit["point"]
		var edge: RoadNetwork.EdgeData = road_network.edges.get(hit["edge_id"])
		if edge == null:
			return
		if front.dot(point - center) <= depth * 0.5:
			return
		var distance := entrance.distance_to(point)
		var minimum := RoadNetwork.total_half(edge.road_class) + 0.15
		if distance < minimum or distance > ACCESS_MAX_DISTANCE:
			return
		access = true
		access_point = point
		access_edge_id = edge.id
		access_distance = distance

	func to_dict() -> Dictionary:
		return {
			"id": id,
			"type": type_id,
			"x": center.x,
			"z": center.y,
			"rotation": rotation,
			"width": width,
			"depth": depth,
			"height": pad_height,
			"foundation": foundation_depth,
		}


var instances: Array = []
var _next_id := 1


func clear() -> void:
	instances.clear()
	_next_id = 1


func add_instance(type_id: String, center: Vector2, rotation: int, road_network: RoadNetwork, pad_height := 0.0, foundation_depth := 0.4) -> Instance:
	var definition := BuildingCatalog.get_definition(type_id)
	if definition.is_empty():
		return null
	var instance := Instance.new()
	instance.id = _next_id
	_next_id += 1
	instance.type_id = type_id
	instance.definition = definition
	instance.center = center
	instance.rotation = wrapi(rotation, 0, 360)
	instance.width = float(definition["width"])
	instance.depth = float(definition["depth"])
	instance.pad_height = pad_height
	instance.foundation_depth = maxf(foundation_depth, 0.0)
	instance.refresh_access(road_network)
	instances.append(instance)
	return instance


func remove_instance(id: int) -> bool:
	for i in instances.size():
		if int(instances[i].id) == id:
			instances.remove_at(i)
			return true
	return false


func find_by_id(id: int) -> Instance:
	for instance in instances:
		if int(instance.id) == id:
			return instance
	return null


func find_at(point: Vector2) -> Instance:
	for instance in instances:
		if instance.contains(point):
			return instance
	return null


func refresh_all_access(road_network: RoadNetwork) -> void:
	for instance in instances:
		instance.refresh_access(road_network)


func overlaps(type_id: String, center: Vector2, rotation: int, ignore_id := -1) -> bool:
	var definition := BuildingCatalog.get_definition(type_id)
	if definition.is_empty():
		return true
	var width := float(definition["width"])
	var depth := float(definition["depth"])
	for instance in instances:
		if int(instance.id) == ignore_id:
			continue
		if obb_overlap(center, rotation, width, depth, instance.center, instance.rotation, instance.width, instance.depth, MIN_GAP):
			return true
	return false


func network_stats() -> Dictionary:
	var stats := {
		"count": instances.size(),
		"residential": 0,
		"commercial": 0,
		"industrial": 0,
		"public": 0,
		"no_access": 0,
		"cost": 0,
	}
	for instance in instances:
		var category := int(instance.definition.get("category", 0))
		match category:
			0:
				stats["residential"] = int(stats["residential"]) + 1
			1:
				stats["commercial"] = int(stats["commercial"]) + 1
			2:
				stats["industrial"] = int(stats["industrial"]) + 1
			3:
				stats["public"] = int(stats["public"]) + 1
		if not instance.access:
			stats["no_access"] = int(stats["no_access"]) + 1
		stats["cost"] = int(stats["cost"]) + int(instance.definition.get("cost", 0))
	return stats


func to_entries() -> Array:
	var result: Array = []
	for instance in instances:
		result.append(instance.to_dict())
	return result


# ---------------------------------------------------------------------------
# Strict save data parsing
# ---------------------------------------------------------------------------

## Returns {"ok": bool, "error": String, "network": BuildingNetwork}.
## Every entry is checked. A bad entry rejects the whole array; nothing is
## skipped, clamped or silently repaired.
static func parse_entries(entries: Variant, road_network: RoadNetwork, terrain: CityTerrain, map_width: int, map_height: int) -> Dictionary:
	if not entries is Array:
		return _error("buildings are not a list")
	var parsed := BuildingNetwork.new()
	var seen_ids: Dictionary = {}
	var half_width := float(map_width) * 0.5
	var half_height := float(map_height) * 0.5
	if terrain == null or terrain.base_heights.is_empty():
		return _error("terrain is not ready for the saved buildings")
	for entry in entries:
		if not entry is Dictionary:
			return _error("building entry is not an object")
		var id_value = entry.get("id")
		if not _is_integral(id_value) or int(id_value) <= 0:
			return _error("building id is invalid")
		var id := int(id_value)
		if seen_ids.has(id):
			return _error("duplicate building id %d" % id)
		seen_ids[id] = true
		var type_id = entry.get("type")
		if not type_id is String:
			return _error("building type is missing")
		var definition := BuildingCatalog.get_definition(type_id)
		if definition.is_empty():
			return _error("unknown building type %s" % String(type_id))
		var x_value = entry.get("x")
		var z_value = entry.get("z")
		var rotation_value = entry.get("rotation")
		var width_value = entry.get("width")
		var depth_value = entry.get("depth")
		var height_value = entry.get("height")
		if not _is_finite_number(x_value) or not _is_finite_number(z_value):
			return _error("building position is invalid")
		if not _is_integral(rotation_value):
			return _error("building rotation is invalid")
		var rotation := wrapi(int(rotation_value), 0, 360)
		if rotation % 90 != 0:
			return _error("building rotation must be a multiple of 90")
		var width := float(definition["width"])
		var depth := float(definition["depth"])
		if not _is_finite_number(width_value) or not is_equal_approx(float(width_value), width):
			return _error("building width does not match its type")
		if not _is_finite_number(depth_value) or not is_equal_approx(float(depth_value), depth):
			return _error("building depth does not match its type")
		if not _is_finite_number(height_value):
			return _error("building pad height is invalid")
		var pad_height := float(height_value)
		if pad_height < terrain.water_level - 0.5 or pad_height > TerrainGenerator.MAX_HEIGHT + 0.5:
			return _error("building pad height is out of range")
		var foundation := 0.4
		if entry.has("foundation"):
			if not _is_finite_number(entry["foundation"]):
				return _error("building foundation is invalid")
			foundation = float(entry["foundation"])
			if foundation < 0.0 or foundation > 8.0:
				return _error("building foundation is out of range")
		var center := Vector2(float(x_value), float(z_value))
		var corners := corners_for(center, rotation, width, depth)
		for corner in corners:
			if absf(corner.x) > half_width - 0.5 or absf(corner.y) > half_height - 0.5:
				return _error("building is outside the map")
		var base_low := INF
		var base_high := -INF
		for sample in _footprint_samples(center, rotation, width, depth):
			var base_height := terrain.get_base_height_at(sample.x, sample.y)
			base_low = minf(base_low, base_height)
			base_high = maxf(base_high, base_height)
		if base_low < terrain.water_level + 0.25:
			return _error("building is on water")
		if pad_height < base_high - 5.0 or pad_height > base_high + 6.0:
			return _error("building pad does not match the terrain")
		if road_network != null and road_conflict(corners, road_network):
			return _error("building overlaps a road")
		for previous in parsed.instances:
			if obb_overlap(center, rotation, width, depth, previous.center, previous.rotation, previous.width, previous.depth, MIN_GAP):
				return _error("saved buildings overlap each other")
		var instance := Instance.new()
		instance.id = id
		instance.type_id = type_id
		instance.definition = definition
		instance.center = center
		instance.rotation = rotation
		instance.width = width
		instance.depth = depth
		instance.pad_height = pad_height
		instance.foundation_depth = foundation
		instance.refresh_access(road_network)
		parsed.instances.append(instance)
		parsed._next_id = maxi(parsed._next_id, id + 1)
	return {"ok": true, "error": "", "network": parsed}


static func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message, "network": null}


static func _is_finite_number(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number)


static func _is_integral(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and is_equal_approx(number, roundf(number))


# ---------------------------------------------------------------------------
# Footprint math
# ---------------------------------------------------------------------------

static func corners_for(center: Vector2, rotation: int, width: float, depth: float) -> PackedVector2Array:
	var angle := deg_to_rad(float(rotation))
	var cosine := cos(angle)
	var sine := sin(angle)
	var right := Vector2(cosine, -sine) * (width * 0.5)
	var up := Vector2(sine, cosine) * (depth * 0.5)
	return PackedVector2Array([
		center - right - up,
		center + right - up,
		center + right + up,
		center - right + up,
	])


static func obb_contains(center: Vector2, rotation: int, width: float, depth: float, point: Vector2) -> bool:
	var angle := deg_to_rad(float(rotation))
	var local := (point - center).rotated(-angle)
	return absf(local.x) <= width * 0.5 and absf(local.y) <= depth * 0.5


static func point_to_obb_distance(point: Vector2, center: Vector2, rotation: int, width: float, depth: float) -> float:
	var angle := deg_to_rad(float(rotation))
	var local := (point - center).rotated(-angle)
	var closest := Vector2(
		clampf(local.x, -width * 0.5, width * 0.5),
		clampf(local.y, -depth * 0.5, depth * 0.5)
	)
	return local.distance_to(closest)


static func obb_overlap(a_center: Vector2, a_rotation: int, a_width: float, a_depth: float, b_center: Vector2, b_rotation: int, b_width: float, b_depth: float, gap := 0.0) -> bool:
	var a_axes := _axes(a_rotation)
	var b_axes := _axes(b_rotation)
	var delta := b_center - a_center
	var half_a := Vector2(a_width, a_depth) * 0.5
	var half_b := Vector2(b_width, b_depth) * 0.5
	for axis in [a_axes[0], a_axes[1], b_axes[0], b_axes[1]]:
		var radius_a := absf(axis.dot(a_axes[0])) * half_a.x + absf(axis.dot(a_axes[1])) * half_a.y
		var radius_b := absf(axis.dot(b_axes[0])) * half_b.x + absf(axis.dot(b_axes[1])) * half_b.y
		if absf(delta.dot(axis)) > radius_a + radius_b + gap:
			return false
	return true


static func _axes(rotation: int) -> Array:
	var angle := deg_to_rad(float(rotation))
	var right := Vector2(cos(angle), -sin(angle))
	var up := Vector2(sin(angle), cos(angle))
	return [right, up]


## Minimum distance from a road centreline to a footprint.
static func road_clearance(corners: PackedVector2Array, road_network: RoadNetwork) -> float:
	if road_network == null or corners.size() != 4:
		return INF
	var best := INF
	for edge_id in road_network.edges:
		var edge: RoadNetwork.EdgeData = road_network.edges[edge_id]
		for i in edge.points.size() - 1:
			var distance := _segment_to_polygon(edge.points[i], edge.points[i + 1], corners)
			if distance < best:
				best = distance
				if best <= 0.0:
					return 0.0
	return best


## True when any road corridor touches the footprint. Each road uses its own
## width, so a wide avenue is checked differently from a street.
static func road_conflict(corners: PackedVector2Array, road_network: RoadNetwork, extra := 0.2) -> bool:
	if road_network == null or corners.size() != 4:
		return false
	for edge_id in road_network.edges:
		var edge: RoadNetwork.EdgeData = road_network.edges[edge_id]
		var best := INF
		for i in edge.points.size() - 1:
			best = minf(best, _segment_to_polygon(edge.points[i], edge.points[i + 1], corners))
			if best <= 0.0:
				break
		if best < RoadNetwork.total_half(edge.road_class) + extra:
			return true
	return false


static func _segment_to_polygon(a: Vector2, b: Vector2, polygon: PackedVector2Array) -> float:
	for i in polygon.size():
		var c := polygon[i]
		var d := polygon[(i + 1) % polygon.size()]
		if _segments_intersect(a, b, c, d):
			return 0.0
	var best := INF
	for i in polygon.size():
		var c := polygon[i]
		var d := polygon[(i + 1) % polygon.size()]
		best = minf(best, _segment_distance(a, b, c, d))
	return best


static func _segments_intersect(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var r := b - a
	var s := d - c
	var denominator := r.cross(s)
	if absf(denominator) < 0.0000001:
		return false
	var difference := c - a
	var t := difference.cross(s) / denominator
	var u := difference.cross(r) / denominator
	return t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0


static func _segment_distance(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> float:
	if _segments_intersect(a, b, c, d):
		return 0.0
	var best := Geometry2D.get_closest_point_to_segment(a, c, d).distance_to(a)
	best = minf(best, Geometry2D.get_closest_point_to_segment(b, c, d).distance_to(b))
	best = minf(best, Geometry2D.get_closest_point_to_segment(c, a, b).distance_to(c))
	best = minf(best, Geometry2D.get_closest_point_to_segment(d, a, b).distance_to(d))
	return best


static func _point_in_polygon(point: Vector2, polygon: PackedVector2Array) -> bool:
	var inside := false
	var count := polygon.size()
	for i in count:
		var a := polygon[i]
		var b := polygon[(i + 1) % count]
		if (a.y > point.y) != (b.y > point.y):
			var x := (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
			if point.x < x:
				inside = not inside
	return inside


static func _footprint_samples(center: Vector2, rotation: int, width: float, depth: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	result.append(center)
	var angle := deg_to_rad(float(rotation))
	var right := Vector2(cos(angle), -sin(angle))
	var up := Vector2(sin(angle), cos(angle))
	for sx in [-0.5, 0.0, 0.5]:
		for sz in [-0.5, 0.0, 0.5]:
			if sx == 0.0 and sz == 0.0:
				continue
			result.append(center + right * width * sx + up * depth * sz)
	return result
