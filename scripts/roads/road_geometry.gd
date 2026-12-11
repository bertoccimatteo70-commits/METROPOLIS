class_name RoadGeometry
extends RefCounted
## Turns road data into renderable surfaces. No scene nodes and no materials
## live here: the renderer owns those.
##
## Asphalt, sidewalk and paint go into separate tile surfaces, so a 16 m road
## tile is one draw call per surface. Junction pads, rounded corners,
## roundabout rings and dead-end caps are all real geometry generated from the
## network, not decorative overlays.

const CHUNK_SIZE := 16.0
const MAX_EDGE_SAMPLES := 110
const SAMPLE_STEP := 2.1
const RING_SEGMENTS := 64
const ISLAND_SEGMENTS := 48
## The ground is graded to the road profile. The road surface sits a few
## centimetres above it so the two meshes never fight for the same pixels.
## Skirt faces close the gap under the outer curbs and the junction edge.
const ROAD_LIFT := 0.055
const SKIRT_DROP := 0.09


class Surface:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func is_empty() -> bool:
		return vertices.is_empty()

	func add_quad_up(a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, color: Color) -> void:
		add_quad(a, b, c, d, Vector3.UP, ua, ub, uc, ud, color)

	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, color: Color) -> void:
		var base := vertices.size()
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		vertices.append(d)
		for i in 4:
			normals.append(normal)
			colors.append(color)
		uvs.append(ua)
		uvs.append(ub)
		uvs.append(uc)
		uvs.append(ud)
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	func add_triangle_up(a: Vector3, b: Vector3, c: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, color: Color) -> void:
		add_triangle(a, b, c, Vector3.UP, ua, ub, uc, color)

	func add_triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, color: Color) -> void:
		var base := vertices.size()
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		for i in 3:
			normals.append(normal)
			colors.append(color)
		uvs.append(ua)
		uvs.append(ub)
		uvs.append(uc)
		indices.append_array([base, base + 1, base + 2])

	func to_arrays() -> Array:
		if is_empty():
			return []
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		return arrays

	func to_mesh(material: Material) -> ArrayMesh:
		if is_empty():
			return null
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, to_arrays())
		if material != null:
			mesh.surface_set_material(0, material)
		return mesh


class TileBuilder:
	var tiles: Dictionary = {}
	var origin := Vector2.ZERO
	var chunk_size := CHUNK_SIZE

	func surface(layer: String, key: Vector2i) -> Surface:
		if not tiles.has(key):
			tiles[key] = {
				"asphalt": Surface.new(),
				"sidewalk": Surface.new(),
				"markings": Surface.new(),
			}
		var tile: Dictionary = tiles[key]
		return tile[layer]

	func key_for(point: Vector3) -> Vector2i:
		return Vector2i(
			floori((point.x - origin.x) / chunk_size),
			floori((point.z - origin.y) / chunk_size)
		)

	func add_quad_up(layer: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2, color: Color) -> void:
		var centroid := (a + b + c + d) * 0.25
		surface(layer, key_for(centroid)).add_quad_up(a, b, c, d, ua, ub, uc, ud, color)

	func add_quad_face(layer: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
		var centroid := (a + b + c + d) * 0.25
		surface(layer, key_for(centroid)).add_quad(a, b, c, d, normal, Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), color)

	func add_triangle_up(layer: String, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
		var centroid := (a + b + c) / 3.0
		surface(layer, key_for(centroid)).add_triangle_up(a, b, c, Vector2.ZERO, Vector2.RIGHT, Vector2.UP, color)


const COLOR_ASPHALT := Color(1.0, 1.0, 1.0)
const COLOR_SIDEWALK := Color(0.82, 0.82, 0.80)
const COLOR_CURB := Color(0.62, 0.63, 0.62)
const COLOR_ISLAND := Color(0.39, 0.43, 0.38)
const COLOR_PAINT := Color(1.0, 1.0, 1.0)


static func build_tiles(network: RoadNetwork, chunk_size: float, world_origin: Vector2) -> Dictionary:
	var builder := TileBuilder.new()
	builder.origin = world_origin
	builder.chunk_size = maxf(chunk_size, 4.0)
	if network == null:
		return builder.tiles
	for edge_id in network.edges:
		_add_edge_surfaces(builder, network, network.edges[edge_id])
	for node_id in network.nodes:
		_add_node_surfaces(builder, network, network.nodes[node_id])
	return builder.tiles


static func _add_edge_surfaces(builder: TileBuilder, network: RoadNetwork, edge: RoadNetwork.EdgeData) -> void:
	var trims := network.edge_trim(edge)
	if edge.length <= trims.x + trims.y + 0.5:
		return
	var t_start := _t_at_distance(edge, trims.x, true)
	var t_end := _t_at_distance(edge, trims.y, false)
	if t_end <= t_start + 0.001:
		return
	var remaining := edge.length - trims.x - trims.y
	var steps := clampi(int(ceil(remaining / SAMPLE_STEP)), 3, MAX_EDGE_SAMPLES)
	var half_asphalt := RoadNetwork.asphalt_half(edge.road_class)
	var half_total := RoadNetwork.total_half(edge.road_class)
	var sidewalk := half_total - half_asphalt
	var distance := 0.0
	var previous := {}
	for i in steps + 1:
		var t := lerpf(t_start, t_end, float(i) / float(steps))
		var point := network.edge_center(edge, t)
		var y := network.edge_height(edge, t) + ROAD_LIFT
		var direction := network.edge_tangent(edge, t)
		var side := Vector2(-direction.y, direction.x)
		var center := Vector3(point.x, y, point.y)
		var side3 := Vector3(side.x, 0.0, side.y)
		var section := {
			"center": center,
			"side": side,
			"left_a": center - side3 * half_asphalt,
			"right_a": center + side3 * half_asphalt,
			"left_s": center - side3 * half_total - Vector3.UP * SKIRT_DROP,
			"right_s": center + side3 * half_total - Vector3.UP * SKIRT_DROP,
			"left_top": center - side3 * half_total + Vector3.UP * RoadNetwork.CURB_HEIGHT,
			"right_top": center + side3 * half_total + Vector3.UP * RoadNetwork.CURB_HEIGHT,
			"left_curb_top": center - side3 * half_asphalt + Vector3.UP * RoadNetwork.CURB_HEIGHT,
			"right_curb_top": center + side3 * half_asphalt + Vector3.UP * RoadNetwork.CURB_HEIGHT,
			"distance": distance,
		}
		if i > 0:
			distance += previous["center"].distance_to(center) + 0.0001
			section["distance"] = distance
			_add_segment_surfaces(builder, previous, section, half_asphalt, sidewalk)
		previous = section
	_add_edge_end_caps(builder, network, edge, t_start, t_end)


static func _add_segment_surfaces(builder: TileBuilder, a: Dictionary, b: Dictionary, half_asphalt: float, sidewalk: float) -> void:
	## The vertical curb faces are built as thin strips and rendered without
	## culling. That keeps the sidewalk readable from every camera angle.
	var v0: float = a["distance"]
	var v1: float = b["distance"]
	builder.add_quad_up("asphalt", a["left_a"], a["right_a"], b["right_a"], b["left_a"],
		Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, v1), Vector2(0.0, v1), COLOR_ASPHALT)

	var left_normal := Vector3(a["side"].x, 0.0, a["side"].y)
	var right_normal := -left_normal
	# Inner curb face, top slab, then outer curb face, on each side.
	builder.add_quad_face("sidewalk", a["left_a"], b["left_a"], b["left_curb_top"], a["left_curb_top"],
		left_normal, COLOR_CURB)
	builder.add_quad_up("sidewalk", a["left_top"], a["left_curb_top"], b["left_curb_top"], b["left_top"],
		Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, v1), Vector2(0.0, v1), COLOR_SIDEWALK)
	builder.add_quad_face("sidewalk", a["left_top"], b["left_top"], b["left_s"], a["left_s"],
		-left_normal, COLOR_CURB)
	builder.add_quad_face("sidewalk", a["right_a"], b["right_a"], b["right_curb_top"], a["right_curb_top"],
		right_normal, COLOR_CURB)
	builder.add_quad_up("sidewalk", a["right_curb_top"], a["right_top"], b["right_top"], b["right_curb_top"],
		Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, v1), Vector2(0.0, v1), COLOR_SIDEWALK)
	builder.add_quad_face("sidewalk", a["right_top"], b["right_top"], b["right_s"], a["right_s"],
		right_normal, COLOR_CURB)

	# Centre paint. A 3 m dash, 3 m gap rhythm is easy to read on both sizes.
	if int(floor((v0 + 1.0) / 3.0)) % 2 == 0:
		var center_a: Vector3 = a["center"]
		var center_b: Vector3 = b["center"]
		var side_a: Vector2 = a["side"]
		var side_b: Vector2 = b["side"]
		var width := 0.09
		var lift := Vector3.UP * 0.016
		builder.add_quad_up("markings",
			center_a - Vector3(side_a.x, 0.0, side_a.y) * width + lift,
			center_a + Vector3(side_a.x, 0.0, side_a.y) * width + lift,
			center_b + Vector3(side_b.x, 0.0, side_b.y) * width + lift,
			center_b - Vector3(side_b.x, 0.0, side_b.y) * width + lift,
			Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, v1), Vector2(0.0, v1), COLOR_PAINT)
	if half_asphalt > 4.0:
		# Avenue: two continuous lane-edge lines.
		for sign_value in [-1.0, 1.0]:
			var inset := half_asphalt - 0.5
			var edge_a: Vector3 = a["center"] + Vector3(a["side"].x, 0.0, a["side"].y) * inset * sign_value
			var edge_b: Vector3 = b["center"] + Vector3(b["side"].x, 0.0, b["side"].y) * inset * sign_value
			var side_width := 0.07
			var lift := Vector3.UP * 0.016
			builder.add_quad_up("markings",
				edge_a - Vector3(a["side"].x, 0.0, a["side"].y) * side_width + lift,
				edge_a + Vector3(a["side"].x, 0.0, a["side"].y) * side_width + lift,
				edge_b + Vector3(b["side"].x, 0.0, b["side"].y) * side_width + lift,
				edge_b - Vector3(b["side"].x, 0.0, b["side"].y) * side_width + lift,
				Vector2(0.0, v0), Vector2(1.0, v0), Vector2(1.0, v1), Vector2(0.0, v1), COLOR_PAINT)


static func _add_edge_end_caps(builder: TileBuilder, network: RoadNetwork, edge: RoadNetwork.EdgeData, t_start: float, t_end: float) -> void:
	for entry in [
		[network.edge_center(edge, t_start), network.edge_tangent(edge, t_start), -1.0],
		[network.edge_center(edge, t_end), network.edge_tangent(edge, t_end), 1.0],
	]:
		var point: Vector2 = entry[0]
		var direction: Vector2 = entry[1] * float(entry[2])
		var side := Vector2(-direction.y, direction.x)
		var y := network.edge_height(edge, t_start if entry[2] < 0.0 else t_end) + ROAD_LIFT
		var center := Vector3(point.x, y, point.y)
		var half_asphalt := RoadNetwork.asphalt_half(edge.road_class)
		var half_total := RoadNetwork.total_half(edge.road_class)
		var outward := Vector3(direction.x, 0.0, direction.y)
		var lift := Vector3.UP * RoadNetwork.CURB_HEIGHT
		var skirt := Vector3.UP * SKIRT_DROP
		builder.add_quad_face("sidewalk",
			center - Vector3(side.x, 0.0, side.y) * half_total + lift,
			center - Vector3(side.x, 0.0, side.y) * half_asphalt + lift,
			center - Vector3(side.x, 0.0, side.y) * half_asphalt - skirt,
			center - Vector3(side.x, 0.0, side.y) * half_total - skirt,
			outward, COLOR_CURB)
		builder.add_quad_face("sidewalk",
			center + Vector3(side.x, 0.0, side.y) * half_total + lift,
			center + Vector3(side.x, 0.0, side.y) * half_asphalt + lift,
			center + Vector3(side.x, 0.0, side.y) * half_asphalt - skirt,
			center + Vector3(side.x, 0.0, side.y) * half_total - skirt,
			outward, COLOR_CURB)
		# The asphalt end itself is filled by a junction pad or a dead-end cap.
		if network.node_degree(network.nodes[edge.a if entry[2] < 0.0 else edge.b]) <= 1:
			_add_dead_end_cap(builder, center, direction, side, half_asphalt, half_total - half_asphalt)


static func _add_dead_end_cap(builder: TileBuilder, center: Vector3, direction: Vector2, side: Vector2, half_asphalt: float, sidewalk: float) -> void:
	var segments := 10
	var previous_asphalt := center - Vector3(side.x, 0.0, side.y) * half_asphalt
	var previous_curb := previous_asphalt + Vector3.UP * RoadNetwork.CURB_HEIGHT
	var previous_outer := center - Vector3(side.x, 0.0, side.y) * (half_asphalt + sidewalk) + Vector3.UP * RoadNetwork.CURB_HEIGHT
	var previous_outer_bottom := previous_outer - Vector3.UP * (RoadNetwork.CURB_HEIGHT + SKIRT_DROP)
	for i in range(1, segments + 1):
		var angle := -PI * 0.5 + PI * float(i) / float(segments)
		var radial := direction * cos(angle) + side * sin(angle)
		var radial3 := Vector3(radial.x, 0.0, radial.y)
		var asphalt_point := center + radial3 * half_asphalt
		var curb_point := asphalt_point + Vector3.UP * RoadNetwork.CURB_HEIGHT
		var outer_point := center + radial3 * (half_asphalt + sidewalk) + Vector3.UP * RoadNetwork.CURB_HEIGHT
		var outer_bottom := outer_point - Vector3.UP * (RoadNetwork.CURB_HEIGHT + SKIRT_DROP)
		builder.add_triangle_up("asphalt", center + Vector3.UP * -0.006, previous_asphalt, asphalt_point, COLOR_ASPHALT)
		builder.add_quad_face("sidewalk", previous_asphalt, asphalt_point, curb_point, previous_curb,
			radial3, COLOR_CURB)
		builder.add_quad_up("sidewalk", previous_curb, curb_point, outer_point, previous_outer,
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), COLOR_SIDEWALK)
		builder.add_quad_face("sidewalk", previous_outer, outer_point, outer_bottom, previous_outer_bottom,
			radial3, COLOR_CURB)
		previous_asphalt = asphalt_point
		previous_curb = curb_point
		previous_outer = outer_point
		previous_outer_bottom = outer_bottom


static func _add_node_surfaces(builder: TileBuilder, network: RoadNetwork, node: RoadNetwork.NodeData) -> void:
	if node.roundabout:
		_add_roundabout(builder, network, node)
		return
	if node.edges.is_empty():
		return
	if node.edges.size() == 1:
		# The end cap is created from the edge side, where the outward
		# direction is known. Nothing else is needed at a dead end.
		return
	var sections: Array = []
	for edge_id in node.edges:
		var edge: RoadNetwork.EdgeData = network.edges[edge_id]
		var at_a := edge.a == node.id
		var trims := network.edge_trim(edge)
		var trim := trims.x if at_a else trims.y
		var t := _t_at_distance(edge, trim, at_a)
		var direction := network.edge_tangent(edge, t)
		if not at_a:
			direction = -direction
		var side := Vector2(-direction.y, direction.x)
		var center := network.edge_center(edge, t)
		var y := node.height + ROAD_LIFT
		sections.append({
			"angle": atan2(direction.y, direction.x),
			"direction": direction,
			"side": side,
			"center2": center,
			"center": Vector3(center.x, y, center.y),
			"half_asphalt": RoadNetwork.asphalt_half(edge.road_class),
			"half_total": RoadNetwork.total_half(edge.road_class),
			"trim": trim,
		})
	sections.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["angle"]) < float(b["angle"]))
	_add_junction_pad(builder, node, sections)
	_add_corner_sidewalks(builder, node, sections)


static func _add_junction_pad(builder: TileBuilder, node: RoadNetwork.NodeData, sections: Array) -> void:
	var points := PackedVector2Array()
	var y := node.height + ROAD_LIFT
	points.append(Vector2(node.position.x, node.position.y))
	for section in sections:
		var center: Vector3 = section["center"]
		var side: Vector2 = section["side"]
		var half: float = section["half_asphalt"]
		var left := center - Vector3(side.x, 0.0, side.y) * half
		var right := center + Vector3(side.x, 0.0, side.y) * half
		points.append(Vector2(left.x, left.z))
		points.append(Vector2(right.x, right.z))
	var hull := convex_hull(points)
	if hull.size() < 3:
		return
	var centroid := Vector2.ZERO
	for point in hull:
		centroid += point
	centroid /= float(hull.size())
	var centroid3 := Vector3(centroid.x, y, centroid.y)
	for i in hull.size():
		var a := Vector3(hull[i].x, y, hull[i].y)
		var b := Vector3(hull[(i + 1) % hull.size()].x, y, hull[(i + 1) % hull.size()].y)
		builder.add_triangle_up("asphalt", centroid3, a, b, COLOR_ASPHALT)
		# Vertical asphalt skirt around the pad closes the edge where open
		# corners have no sidewalk patch.
		var edge_vector := b - a
		var normal := Vector3(edge_vector.z, 0.0, -edge_vector.x).normalized()
		var bottom_a := a - Vector3.UP * SKIRT_DROP
		var bottom_b := b - Vector3.UP * SKIRT_DROP
		builder.add_quad_face("asphalt", a, bottom_a, bottom_b, b, normal, COLOR_ASPHALT)


static func _add_corner_sidewalks(builder: TileBuilder, node: RoadNetwork.NodeData, sections: Array) -> void:
	var count := sections.size()
	if count < 2:
		return
	var radius: float = node_trim_for_sections(sections)
	var y := node.height + ROAD_LIFT
	for i in count:
		var a: Dictionary = sections[i]
		var b: Dictionary = sections[(i + 1) % count]
		var gap := wrapf(float(b["angle"]) - float(a["angle"]), 0.0, TAU)
		if gap <= 0.02:
			continue
		if gap > PI - 0.06:
			# Reflex and straight-through openings. Their sidewalks meet in
			# the edge strips; an arc around the node would cover the road.
			continue
		var alpha_a := atan2(float(a["half_total"]), maxf(radius, 0.1))
		var alpha_b := atan2(float(b["half_total"]), maxf(radius, 0.1))
		var start := float(a["angle"]) + alpha_a
		var end := float(b["angle"]) - alpha_b
		if end < start:
			end += TAU
		var span := end - start
		if span <= 0.03:
			continue
		var outer := sqrt(radius * radius + pow(maxf(float(a["half_total"]), float(b["half_total"])), 2.0)) + 0.04
		var segments := maxi(2, int(ceil(span / 0.17)))
		var inner_radius := radius
		for s in segments:
			var angle0 := lerpf(start, end, float(s) / float(segments))
			var angle1 := lerpf(start, end, float(s + 1) / float(segments))
			var in0 := Vector3(node.position.x + cos(angle0) * inner_radius, y + RoadNetwork.CURB_HEIGHT, node.position.y + sin(angle0) * inner_radius)
			var out0 := Vector3(node.position.x + cos(angle0) * outer, y + RoadNetwork.CURB_HEIGHT, node.position.y + sin(angle0) * outer)
			var in1 := Vector3(node.position.x + cos(angle1) * inner_radius, y + RoadNetwork.CURB_HEIGHT, node.position.y + sin(angle1) * inner_radius)
			var out1 := Vector3(node.position.x + cos(angle1) * outer, y + RoadNetwork.CURB_HEIGHT, node.position.y + sin(angle1) * outer)
			builder.add_quad_up("sidewalk", in0, out0, out1, in1,
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), COLOR_SIDEWALK)
			var normal0 := Vector3(cos(angle0), 0.0, sin(angle0))
			var normal1 := Vector3(cos(angle1), 0.0, sin(angle1))
			var bottom0 := out0 - Vector3.UP * (RoadNetwork.CURB_HEIGHT + SKIRT_DROP)
			var bottom1 := out1 - Vector3.UP * (RoadNetwork.CURB_HEIGHT + SKIRT_DROP)
			builder.add_quad_face("sidewalk", out0, out1, bottom1, bottom0, (normal0 + normal1).normalized(), COLOR_CURB)


static func node_trim_for_sections(sections: Array) -> float:
	var largest := 0.0
	for section in sections:
		largest = maxf(largest, float(section["half_total"]))
	return largest + 0.4


static func _add_roundabout(builder: TileBuilder, network: RoadNetwork, node: RoadNetwork.NodeData) -> void:
	var center := Vector3(node.position.x, node.height + ROAD_LIFT, node.position.y)
	var half := RoadNetwork.RING_ASPHALT_HALF
	var inner := RoadNetwork.RING_RADIUS - half
	var outer := RoadNetwork.RING_RADIUS + half
	for i in RING_SEGMENTS:
		var a0 := TAU * float(i) / float(RING_SEGMENTS)
		var a1 := TAU * float(i + 1) / float(RING_SEGMENTS)
		var in0 := center + Vector3(cos(a0), 0.0, sin(a0)) * inner
		var out0 := center + Vector3(cos(a0), 0.0, sin(a0)) * outer
		var in1 := center + Vector3(cos(a1), 0.0, sin(a1)) * inner
		var out1 := center + Vector3(cos(a1), 0.0, sin(a1)) * outer
		builder.add_quad_up("asphalt", in0, out0, out1, in1,
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), COLOR_ASPHALT)
		if i % 2 == 0:
			var mid := (a0 + a1) * 0.5
			var radial := Vector3(cos(mid), 0.0, sin(mid))
			var tangent := Vector3(-radial.z, 0.0, radial.x)
			var dash_center := center + radial * RoadNetwork.RING_RADIUS + Vector3.UP * 0.016
			var half_length := TAU * RoadNetwork.RING_RADIUS / float(RING_SEGMENTS) * 0.42
			builder.add_quad_up("markings",
				dash_center - tangent * half_length - radial * 0.09,
				dash_center + tangent * half_length - radial * 0.09,
				dash_center + tangent * half_length + radial * 0.09,
				dash_center - tangent * half_length + radial * 0.09,
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), COLOR_PAINT)

	# Curb and island. The island is a paved planter, not a fake grass decal.
	var island_radius := inner - 0.35
	var curb_top := node.height + RoadNetwork.CURB_HEIGHT
	for i in ISLAND_SEGMENTS:
		var a0 := TAU * float(i) / float(ISLAND_SEGMENTS)
		var a1 := TAU * float(i + 1) / float(ISLAND_SEGMENTS)
		var radial0 := Vector3(cos(a0), 0.0, sin(a0))
		var radial1 := Vector3(cos(a1), 0.0, sin(a1))
		var top0 := center + radial0 * inner + Vector3.UP * RoadNetwork.CURB_HEIGHT
		var top1 := center + radial1 * inner + Vector3.UP * RoadNetwork.CURB_HEIGHT
		var in0 := center + radial0 * island_radius + Vector3.UP * RoadNetwork.CURB_HEIGHT
		var in1 := center + radial1 * island_radius + Vector3.UP * RoadNetwork.CURB_HEIGHT
		builder.add_quad_up("sidewalk", in0, top0, top1, in1,
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), COLOR_SIDEWALK)
		builder.add_quad_face("sidewalk", top0, top1, center + radial1 * inner, center + radial0 * inner,
			(radial0 + radial1).normalized(), COLOR_CURB)
		builder.add_triangle_up("sidewalk", center + Vector3.UP * 0.11, center + radial0 * island_radius + Vector3.UP * 0.11,
			center + radial1 * island_radius + Vector3.UP * 0.11, COLOR_ISLAND)

	# Outer sidewalk is masked at the approach mouths.
	var approaches: Array[float] = []
	for edge_id in node.edges:
		var edge: RoadNetwork.EdgeData = network.edges[edge_id]
		approaches.append(float(node.ports.get(edge_id, 0.0)))
	approaches.sort()
	var sidewalk_inner := outer
	var sidewalk_outer := outer + RoadNetwork.RING_SIDEWALK
	var rings := 1 if approaches.is_empty() else approaches.size()
	for i in rings:
		var start := 0.0
		var end := TAU
		if not approaches.is_empty():
			if i == approaches.size() - 1:
				var gap_start := approaches[i]
				var gap_end := approaches[0] + TAU
				start = gap_start + _roundabout_mouth(network, node, gap_start)
				end = gap_end - _roundabout_mouth(network, node, approaches[0])
			else:
				start = approaches[i] + _roundabout_mouth(network, node, approaches[i])
				end = approaches[i + 1] - _roundabout_mouth(network, node, approaches[i + 1])
		var span := end - start
		if span <= 0.02:
			continue
		var segments := maxi(3, int(ceil(span / 0.17)))
		for s in segments:
			var a0 := lerpf(start, end, float(s) / float(segments))
			var a1 := lerpf(start, end, float(s + 1) / float(segments))
			var dir0 := Vector3(cos(a0), 0.0, sin(a0))
			var dir1 := Vector3(cos(a1), 0.0, sin(a1))
			var in0 := center + dir0 * sidewalk_inner + Vector3.UP * RoadNetwork.CURB_HEIGHT
			var out0 := center + dir0 * sidewalk_outer + Vector3.UP * RoadNetwork.CURB_HEIGHT
			var in1 := center + dir1 * sidewalk_inner + Vector3.UP * RoadNetwork.CURB_HEIGHT
			var out1 := center + dir1 * sidewalk_outer + Vector3.UP * RoadNetwork.CURB_HEIGHT
			builder.add_quad_up("sidewalk", in0, out0, out1, in1,
				Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), COLOR_SIDEWALK)
			builder.add_quad_face("sidewalk", out0, out1,
				out1 - Vector3.UP * (RoadNetwork.CURB_HEIGHT + SKIRT_DROP), out0 - Vector3.UP * (RoadNetwork.CURB_HEIGHT + SKIRT_DROP),
				(dir0 + dir1).normalized(), COLOR_CURB)


static func _roundabout_mouth(network: RoadNetwork, node: RoadNetwork.NodeData, angle: float) -> float:
	var nearest_edge: RoadNetwork.EdgeData = null
	var nearest_delta := INF
	for edge_id in node.edges:
		var edge: RoadNetwork.EdgeData = network.edges[edge_id]
		var delta := absf(wrapf(float(node.ports.get(edge_id, 0.0)) - angle, -PI, PI))
		if delta < nearest_delta:
			nearest_delta = delta
			nearest_edge = edge
	if nearest_edge == null:
		return 0.0
	return atan2(RoadNetwork.total_half(nearest_edge.road_class) + 0.15, RoadNetwork.roundabout_outer_sidewalk()) + 0.02


static func _t_at_distance(edge: RoadNetwork.EdgeData, distance: float, from_start: bool) -> float:
	if distance <= 0.0:
		return 0.0 if from_start else 1.0
	var points := edge.points
	var count := points.size()
	if count < 2:
		return 0.0 if from_start else 1.0
	var travelled := 0.0
	if from_start:
		for i in count - 1:
			var step := points[i].distance_to(points[i + 1])
			if travelled + step >= distance:
				var fraction := (distance - travelled) / maxf(step, 0.0001)
				return lerpf(edge.sample_t[i], edge.sample_t[i + 1], clampf(fraction, 0.0, 1.0))
			travelled += step
		return 1.0
	for i in range(count - 1, 0, -1):
		var step := points[i].distance_to(points[i - 1])
		if travelled + step >= distance:
			var fraction := (distance - travelled) / maxf(step, 0.0001)
			return lerpf(edge.sample_t[i], edge.sample_t[i - 1], clampf(fraction, 0.0, 1.0))
		travelled += step
	return 0.0


static func convex_hull(points: PackedVector2Array) -> PackedVector2Array:
	var sorted: Array = Array(points)
	sorted.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		if absf(a.x - b.x) < 0.0001:
			return a.y < b.y
		return a.x < b.x
	)
	if sorted.size() < 3:
		return PackedVector2Array(sorted)
	var lower: Array = []
	for point: Vector2 in sorted:
		while lower.size() >= 2 and _cross(lower[lower.size() - 2], lower[lower.size() - 1], point) <= 0.0:
			lower.remove_at(lower.size() - 1)
		lower.append(point)
	var upper: Array = []
	for i in range(sorted.size() - 1, -1, -1):
		var point: Vector2 = sorted[i]
		while upper.size() >= 2 and _cross(upper[upper.size() - 2], upper[upper.size() - 1], point) <= 0.0:
			upper.remove_at(upper.size() - 1)
		upper.append(point)
	lower.remove_at(lower.size() - 1)
	upper.remove_at(upper.size() - 1)
	lower.append_array(upper)
	return PackedVector2Array(lower)


static func _cross(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


static func build_preview_edges(network: RoadNetwork, edge_ids: Array, y_offset := 0.36) -> Array:
	var surface := Surface.new()
	for edge_id in edge_ids:
		if not network.edges.has(edge_id):
			continue
		var edge: RoadNetwork.EdgeData = network.edges[edge_id]
		var half := RoadNetwork.asphalt_half(edge.road_class)
		var steps := clampi(int(ceil(edge.length / 2.0)), 4, 80)
		var previous_left := Vector3.ZERO
		var previous_right := Vector3.ZERO
		var lift := Vector3.UP * y_offset
		for i in steps + 1:
			var t := float(i) / float(steps)
			var point := network.edge_center(edge, t)
			var y := network.edge_height(edge, t)
			var direction := network.edge_tangent(edge, t)
			var side := Vector2(-direction.y, direction.x)
			var center := Vector3(point.x, y, point.y) + lift
			var left := center - Vector3(side.x, 0.0, side.y) * half
			var right := center + Vector3(side.x, 0.0, side.y) * half
			if i > 0:
				surface.add_quad_up(previous_left, previous_right, right, left,
					Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color.WHITE)
			previous_left = left
			previous_right = right
	return surface.to_arrays()


static func build_roundabout_preview(position: Vector3, y_offset := 0.36) -> Array:
	var surface := Surface.new()
	var radius := RoadNetwork.RING_RADIUS
	var half := RoadNetwork.RING_ASPHALT_HALF
	for i in RING_SEGMENTS:
		var a0 := TAU * float(i) / float(RING_SEGMENTS)
		var a1 := TAU * float(i + 1) / float(RING_SEGMENTS)
		var c := position + Vector3.UP * y_offset
		var in0 := c + Vector3(cos(a0), 0.0, sin(a0)) * (radius - half)
		var out0 := c + Vector3(cos(a0), 0.0, sin(a0)) * (radius + half)
		var in1 := c + Vector3(cos(a1), 0.0, sin(a1)) * (radius - half)
		var out1 := c + Vector3(cos(a1), 0.0, sin(a1)) * (radius + half)
		surface.add_quad_up(in0, out0, out1, in1,
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color.WHITE)
	return surface.to_arrays()


static func build_marker(position: Vector3, radius := 1.0, y_offset := 0.5) -> Array:
	var surface := Surface.new()
	var center := position + Vector3.UP * y_offset
	var segments := 24
	for i in segments:
		var a0 := TAU * float(i) / float(segments)
		var a1 := TAU * float(i + 1) / float(segments)
		var r0 := radius
		var r1 := radius * 0.72
		var in0 := center + Vector3(cos(a0), 0.0, sin(a0)) * r1
		var out0 := center + Vector3(cos(a0), 0.0, sin(a0)) * r0
		var in1 := center + Vector3(cos(a1), 0.0, sin(a1)) * r1
		var out1 := center + Vector3(cos(a1), 0.0, sin(a1)) * r0
		surface.add_quad_up(in0, out0, out1, in1,
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color.WHITE)
	return surface.to_arrays()


## A raised edge outline for the demolition hover. It is slightly larger than
## the road so the red target is readable over the asphalt.
static func build_edge_outline(network: RoadNetwork, edge_id: int, y_offset := 0.4) -> Array:
	if not network.edges.has(edge_id):
		return []
	var surface := Surface.new()
	var edge: RoadNetwork.EdgeData = network.edges[edge_id]
	var half := RoadNetwork.total_half(edge.road_class) + 0.35
	var inner := RoadNetwork.asphalt_half(edge.road_class) * 0.2
	var steps := clampi(int(ceil(edge.length / 2.0)), 4, 80)
	var left0 := PackedVector3Array()
	var right0 := PackedVector3Array()
	var left1 := PackedVector3Array()
	var right1 := PackedVector3Array()
	for i in steps + 1:
		var t := float(i) / float(steps)
		var point := network.edge_center(edge, t)
		var y := network.edge_height(edge, t) + y_offset
		var direction := network.edge_tangent(edge, t)
		var side := Vector2(-direction.y, direction.x)
		var center := Vector3(point.x, y, point.y)
		var side3 := Vector3(side.x, 0.0, side.y)
		left0.append(center - side3 * half)
		right0.append(center + side3 * half)
		left1.append(center - side3 * inner)
		right1.append(center + side3 * inner)
	for i in steps:
		surface.add_quad_up(left0[i], left1[i], left1[i + 1], left0[i + 1],
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color.WHITE)
		surface.add_quad_up(right1[i], right0[i], right0[i + 1], right1[i + 1],
			Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1), Color.WHITE)
	return surface.to_arrays()
