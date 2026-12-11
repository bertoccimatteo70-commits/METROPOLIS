class_name BuildingGeometry
extends RefCounted
## Turns building instances into triangle surfaces. The renderer owns the
## materials and the tile meshes. Geometry is generated from the definition
## dimensions; every style has its own roof, windows, entrance and details.

const CHUNK_SIZE := 16.0
const LAYERS := ["walls", "roof", "glass", "trim", "foundation"]
const PREVIEW_LAYER := "preview"


class Surface:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func is_empty() -> bool:
		return vertices.is_empty()

	func add_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, color: Color) -> void:
		# Keep every face correctly wound for back-face culling. The cross
		# product of a clockwise face points away from its normal.
		var cross := (b - a).cross(c - a)
		if cross.dot(normal) > 0.0:
			var swap := b
			b = d
			d = swap
		var base := vertices.size()
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		vertices.append(d)
		for i in 4:
			normals.append(normal.normalized())
			colors.append(color)
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	func add_triangle(a: Vector3, b: Vector3, c: Vector3, normal: Vector3, color: Color) -> void:
		var cross := (b - a).cross(c - a)
		if cross.dot(normal) > 0.0:
			var swap := b
			b = c
			c = swap
		var base := vertices.size()
		vertices.append(a)
		vertices.append(b)
		vertices.append(c)
		for i in 3:
			normals.append(normal.normalized())
			colors.append(color)
		indices.append_array([base, base + 1, base + 2])

	func to_arrays() -> Array:
		if is_empty():
			return []
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		return arrays


class Builder:
	var tiles: Dictionary = {}
	var origin := Vector2.ZERO
	var chunk_size := CHUNK_SIZE
	var merge_layers := false
	var preview := false
	var basis := Basis.IDENTITY
	var world_origin := Vector3.ZERO

	func begin(instance_position: Vector2, rotation_degrees: int, pad_height: float) -> void:
		basis = Basis(Vector3.UP, deg_to_rad(float(rotation_degrees)))
		world_origin = Vector3(instance_position.x, pad_height, instance_position.y)

	func _key_for(point: Vector3) -> Vector2i:
		return Vector2i(
			floori((point.x - origin.x) / chunk_size),
			floori((point.z - origin.y) / chunk_size)
		)

	func _surface_at(layer: String, point: Vector3) -> Surface:
		if not tiles.has(_key_for(point)):
			var layers := {}
			if merge_layers:
				layers[PREVIEW_LAYER] = Surface.new()
			else:
				for name in LAYERS:
					layers[name] = Surface.new()
			tiles[_key_for(point)] = layers
		return tiles[_key_for(point)][layer]

	func world(point: Vector3) -> Vector3:
		return world_origin + basis * point

	func normal(direction: Vector3) -> Vector3:
		return (basis * direction).normalized()

	func add_quad(layer: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal_local: Vector3, color: Color) -> void:
		var wa := world(a)
		var wb := world(b)
		var wc := world(c)
		var wd := world(d)
		var target := PREVIEW_LAYER if merge_layers else layer
		_surface_at(target, (wa + wb + wc + wd) * 0.25).add_quad(wa, wb, wc, wd, normal(normal_local), Color.WHITE if preview else BuildingGeometry._linear(color))

	func add_triangle(layer: String, a: Vector3, b: Vector3, c: Vector3, normal_local: Vector3, color: Color) -> void:
		var wa := world(a)
		var wb := world(b)
		var wc := world(c)
		var target := PREVIEW_LAYER if merge_layers else layer
		_surface_at(target, (wa + wb + wc) / 3.0).add_triangle(wa, wb, wc, normal(normal_local), Color.WHITE if preview else BuildingGeometry._linear(color))

	func add_face(layer: String, center: Vector3, right: Vector3, up: Vector3, half_right: float, half_up: float, normal_local: Vector3, color: Color) -> void:
		var a := center - right * half_right + up * half_up
		var b := center + right * half_right + up * half_up
		var c := center + right * half_right - up * half_up
		var d := center - right * half_right - up * half_up
		add_quad(layer, a, b, c, d, normal_local, color)

	func add_box(layer: String, center: Vector3, size: Vector3, color: Color, skip_bottom := false) -> void:
		var hx := size.x * 0.5
		var hy := size.y * 0.5
		var hz := size.z * 0.5
		add_face(layer, center + Vector3(hx, 0, 0), Vector3(0, 0, -1), Vector3.UP, hz, hy, Vector3.RIGHT, color)
		add_face(layer, center + Vector3(-hx, 0, 0), Vector3(0, 0, 1), Vector3.UP, hz, hy, Vector3.LEFT, color)
		add_face(layer, center + Vector3(0, 0, hz), Vector3.RIGHT, Vector3.UP, hx, hy, Vector3.BACK, color)
		add_face(layer, center + Vector3(0, 0, -hz), Vector3.LEFT, Vector3.UP, hx, hy, Vector3.FORWARD, color)
		add_face(layer, center + Vector3(0, hy, 0), Vector3.RIGHT, Vector3(0, 0, -1), hx, hz, Vector3.UP, color)
		if not skip_bottom:
			add_face(layer, center + Vector3(0, -hy, 0), Vector3.RIGHT, Vector3(0, 0, 1), hx, hz, Vector3.DOWN, color)

	func add_quad_local(layer: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal_local: Vector3, color: Color) -> void:
		add_quad(layer, a, b, c, d, normal_local, color)

	func add_cylinder(layer: String, center: Vector3, radius: float, height: float, segments: int, color: Color, cap := true) -> void:
		for i in segments:
			var a0 := TAU * float(i) / float(segments)
			var a1 := TAU * float(i + 1) / float(segments)
			var p0 := Vector3(cos(a0) * radius, 0, sin(a0) * radius)
			var p1 := Vector3(cos(a1) * radius, 0, sin(a1) * radius)
			var normal_mid := Vector3(cos((a0 + a1) * 0.5), 0, sin((a0 + a1) * 0.5))
			add_quad(layer,
				center + p0 + Vector3(0, -height * 0.5, 0),
				center + p1 + Vector3(0, -height * 0.5, 0),
				center + p1 + Vector3(0, height * 0.5, 0),
				center + p0 + Vector3(0, height * 0.5, 0),
				normal_mid, color)
			if cap:
				add_triangle(layer,
					center + Vector3(0, height * 0.5, 0),
					center + p0 + Vector3(0, height * 0.5, 0),
					center + p1 + Vector3(0, height * 0.5, 0),
					Vector3.UP, color.darkened(0.08))

	func add_disc_facing(layer: String, center: Vector3, radius: float, normal_local: Vector3, segments: int, color: Color) -> void:
		var n := normal_local.normalized()
		var right := n.cross(Vector3.UP)
		if right.length_squared() < 0.0001:
			right = Vector3.RIGHT
		right = right.normalized()
		var up := right.cross(n).normalized()
		for i in segments:
			var a0 := TAU * float(i) / float(segments)
			var a1 := TAU * float(i + 1) / float(segments)
			add_triangle(layer,
				center + n * 0.01,
				center + right * cos(a0) * radius + up * sin(a0) * radius,
				center + right * cos(a1) * radius + up * sin(a1) * radius,
				n, color)

	func add_disc(layer: String, center: Vector3, radius: float, segments: int, color: Color) -> void:
		for i in segments:
			var a0 := TAU * float(i) / float(segments)
			var a1 := TAU * float(i + 1) / float(segments)
			add_triangle(layer,
				center,
				center + Vector3(cos(a0) * radius, 0, sin(a0) * radius),
				center + Vector3(cos(a1) * radius, 0, sin(a1) * radius),
				Vector3.UP, color)


static func _linear(color: Color) -> Color:
	return color.srgb_to_linear()


## The builder puts merged preview surfaces in the tile that contains them, so
## a preview near the map edge is not always tile (0, 0).
static func _merged_arrays(builder: Builder) -> Array:
	for key in builder.tiles:
		var layers: Dictionary = builder.tiles[key]
		if layers.has(PREVIEW_LAYER):
			return layers[PREVIEW_LAYER].to_arrays()
	return []


# ---------------------------------------------------------------------------
# Tile build
# ---------------------------------------------------------------------------

static func build_tiles(instances: Array, chunk_size: float, world_origin: Vector2) -> Dictionary:
	var builder := Builder.new()
	builder.origin = world_origin
	builder.chunk_size = maxf(chunk_size, 4.0)
	for instance in instances:
		if instance == null or instance.definition.is_empty():
			continue
		builder.begin(instance.center, instance.rotation, instance.pad_height)
		_append_building(builder, instance)
	return builder.tiles


static func build_preview(definition: Dictionary, center: Vector2, rotation: int, pad_height: float, foundation_depth: float, pad_size := Vector2.ZERO) -> Array:
	if definition.is_empty():
		return []
	var builder := Builder.new()
	builder.merge_layers = true
	builder.preview = true
	builder.begin(center, rotation, pad_height)
	var width := float(definition["width"])
	var depth := float(definition["depth"])
	_add_foundation(builder, width, depth, foundation_depth, pad_size)
	_append_style(builder, definition, width, depth, 0.0)
	_add_preview_markers(builder, width, depth)
	return _merged_arrays(builder)


static func build_selection(instance, color := Color(1.0, 0.72, 0.30, 0.95)) -> Array:
	if instance == null:
		return []
	var builder := Builder.new()
	builder.merge_layers = true
	builder.preview = true
	builder.begin(instance.center, instance.rotation, instance.pad_height)
	var width: float = instance.width
	var depth: float = instance.depth
	var top := float(instance.definition.get("height", 4.0)) + 3.4
	var corners := [
		Vector3(-width * 0.5, 0, -depth * 0.5),
		Vector3(width * 0.5, 0, -depth * 0.5),
		Vector3(width * 0.5, 0, depth * 0.5),
		Vector3(-width * 0.5, 0, depth * 0.5),
	]
	var thickness := 0.12
	for corner in corners:
		builder.add_box("trim", corner + Vector3(0, top * 0.5, 0), Vector3(thickness, top, thickness), color)
		builder.add_box("trim", corner + Vector3(0, top, 0), Vector3(thickness * 1.4, thickness, thickness * 1.4), color)
	for i in 4:
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		var middle := (a + b) * 0.5 + Vector3(0, top, 0)
		var length := a.distance_to(b)
		var direction := (b - a).normalized()
		var edge_size := Vector3(length, thickness, thickness) if absf(direction.x) > 0.5 else Vector3(thickness, thickness, length)
		builder.add_box("trim", middle, edge_size, color)
	# Footprint ring on the pad, outside the walls.
	_add_ring(builder, width + 0.8, depth + 0.8, 0.08, 0.12, color)
	return _merged_arrays(builder)


static func build_access_line(from: Vector2, to: Vector2, height: float, color := Color(1, 1, 1, 1)) -> Array:
	var surface := Surface.new()
	var direction := to - from
	var length := direction.length()
	if length < 0.01:
		return []
	var side := Vector2(-direction.y, direction.x).normalized() * 0.22
	var y := height + 0.09
	var a := Vector3(from.x + side.x, y, from.y + side.y)
	var b := Vector3(from.x - side.x, y, from.y - side.y)
	var c := Vector3(to.x - side.x, y, to.y - side.y)
	var d := Vector3(to.x + side.x, y, to.y + side.y)
	surface.add_quad(a, b, c, d, Vector3.UP, color)
	# A ring at the road end makes the access point easy to read.
	var rings := 14
	for i in rings:
		var a0 := TAU * float(i) / float(rings)
		var a1 := TAU * float(i + 1) / float(rings)
		surface.add_quad(
			Vector3(to.x + cos(a0) * 0.55, y, to.y + sin(a0) * 0.55),
			Vector3(to.x + cos(a0) * 0.95, y, to.y + sin(a0) * 0.95),
			Vector3(to.x + cos(a1) * 0.95, y, to.y + sin(a1) * 0.95),
			Vector3(to.x + cos(a1) * 0.55, y, to.y + sin(a1) * 0.55),
			Vector3.UP, color)
	return surface.to_arrays()


static func build_footprint(definition: Dictionary, center: Vector2, rotation: int, height: float) -> Array:
	if definition.is_empty():
		return []
	var builder := Builder.new()
	builder.merge_layers = true
	builder.preview = true
	builder.begin(center, rotation, height)
	_add_ring(builder, float(definition["width"]), float(definition["depth"]), 0.12, 0.35, Color.WHITE)
	return _merged_arrays(builder)


static func _add_ring(builder: Builder, width: float, depth: float, thickness: float, height: float, color: Color) -> void:
	var hw := width * 0.5
	var hd := depth * 0.5
	var y := height
	for entry in [
		[Vector3(0, 0, -hd), Vector3(width + thickness, 0, thickness)],
		[Vector3(0, 0, hd), Vector3(width + thickness, 0, thickness)],
		[Vector3(-hw, 0, 0), Vector3(thickness, 0, depth)],
		[Vector3(hw, 0, 0), Vector3(thickness, 0, depth)],
	]:
		builder.add_box("trim", Vector3(entry[0].x, y, entry[0].z), Vector3(entry[1].x, 0.06, entry[1].z), color)


# ---------------------------------------------------------------------------
# Building styles
# ---------------------------------------------------------------------------

static func _append_building(builder: Builder, instance) -> void:
	var definition: Dictionary = instance.definition
	var width: float = instance.width
	var depth: float = instance.depth
	_add_foundation(builder, width, depth, instance.foundation_depth, Vector2.ZERO)
	_append_style(builder, definition, width, depth, 0.0)


static func _append_style(builder: Builder, definition: Dictionary, width: float, depth: float, base_y: float) -> void:
	var style := String(definition.get("style", "cottage"))
	var wall := BuildingCatalog.wall_color(definition)
	var trim := BuildingCatalog.trim_color(definition)
	var roof := BuildingCatalog.roof_color(definition)
	var glass := BuildingCatalog.glass_color(definition)
	var height := float(definition["height"])
	var floors := int(definition["floors"])
	match style:
		"cottage":
			_cottage(builder, width, depth, height, wall, trim, roof, glass)
		"townhouse":
			_townhouse(builder, width, depth, height, floors, wall, trim, roof, glass)
		"apartment":
			_apartment(builder, width, depth, height, floors, wall, trim, roof, glass)
		"shop":
			_shop(builder, width, depth, height, wall, trim, roof, glass)
		"office":
			_office(builder, width, depth, height, floors, wall, trim, roof, glass)
		"retail":
			_retail(builder, width, depth, height, floors, wall, trim, roof, glass)
		"factory":
			_factory(builder, width, depth, height, wall, trim, roof, glass)
		"warehouse":
			_warehouse(builder, width, depth, height, wall, trim, roof, glass)
		"workshop":
			_workshop(builder, width, depth, height, wall, trim, roof, glass)
		"school":
			_school(builder, width, depth, height, floors, wall, trim, roof, glass)
		"hospital":
			_hospital(builder, width, depth, height, floors, wall, trim, roof, glass)
		"townhall":
			_townhall(builder, width, depth, height, floors, wall, trim, roof, glass)


static func _add_foundation(builder: Builder, width: float, depth: float, foundation_depth: float, pad_size: Vector2) -> void:
	var drop := maxf(foundation_depth, 0.35)
	var footprint := Vector2(
		pad_size.x if pad_size.x > 0.0 else width + 0.6,
		pad_size.y if pad_size.y > 0.0 else depth + 0.6
	)
	var foundation := Color("9b968a")
	builder.add_box("foundation", Vector3(0, -drop * 0.5 + 0.04, 0), Vector3(footprint.x, drop, footprint.y), foundation)
	builder.add_box("foundation", Vector3(0, 0.09, 0), Vector3(footprint.x + 0.18, 0.18, footprint.y + 0.18), foundation.darkened(0.12))
	# A paved apron in front of the entrance.
	builder.add_box("foundation", Vector3(0, 0.045, depth * 0.5 + 0.9), Vector3(3.0, 0.09, 1.5), Color("b9b3a6"))


static func _add_flat_roof(builder: Builder, width: float, depth: float, height: float, wall: Color, trim: Color, roof: Color) -> void:
	builder.add_box("roof", Vector3(0, height + 0.12, 0), Vector3(width + 0.35, 0.28, depth + 0.35), roof)
	var parapet := 0.62
	builder.add_box("walls", Vector3(0, height + 0.42, -depth * 0.5 - 0.15), Vector3(width + 0.35, parapet, 0.3), wall.darkened(0.08))
	builder.add_box("walls", Vector3(0, height + 0.42, depth * 0.5 + 0.15), Vector3(width + 0.35, parapet, 0.3), wall.darkened(0.08))
	builder.add_box("walls", Vector3(-width * 0.5 - 0.15, height + 0.42, 0), Vector3(0.3, parapet, depth + 0.35), wall.darkened(0.08))
	builder.add_box("walls", Vector3(width * 0.5 + 0.15, height + 0.42, 0), Vector3(0.3, parapet, depth + 0.35), wall.darkened(0.08))
	builder.add_box("trim", Vector3(0, height + 0.05, depth * 0.5 + 0.18), Vector3(width + 0.4, 0.1, 0.1), trim)
	builder.add_box("trim", Vector3(0, height + 0.05, -depth * 0.5 - 0.18), Vector3(width + 0.4, 0.1, 0.1), trim)


static func _add_gable_roof(builder: Builder, width: float, depth: float, height: float, rise: float, wall: Color, roof: Color, trim: Color) -> void:
	var hw := width * 0.5 + 0.55
	var hd := depth * 0.5 + 0.55
	var ridge := height + rise
	var front_normal := Vector3(0, depth * 0.5, rise * 0.5).normalized()
	var back_normal := Vector3(0, depth * 0.5, -rise * 0.5).normalized()
	builder.add_quad("roof", Vector3(-hw, height, hd), Vector3(hw, height, hd), Vector3(hw, ridge, 0), Vector3(-hw, ridge, 0), front_normal, roof)
	builder.add_quad("roof", Vector3(hw, height, -hd), Vector3(-hw, height, -hd), Vector3(-hw, ridge, 0), Vector3(hw, ridge, 0), back_normal, roof)
	builder.add_triangle("walls", Vector3(-width * 0.5, height, -depth * 0.5), Vector3(-width * 0.5, height, depth * 0.5), Vector3(-width * 0.5, ridge, 0), Vector3.LEFT, wall.darkened(0.06))
	builder.add_triangle("walls", Vector3(width * 0.5, height, depth * 0.5), Vector3(width * 0.5, height, -depth * 0.5), Vector3(width * 0.5, ridge, 0), Vector3.RIGHT, wall.darkened(0.06))
	builder.add_box("roof", Vector3(0, ridge + 0.03, 0), Vector3(width + 1.05, 0.14, 0.3), roof.darkened(0.22))
	builder.add_box("trim", Vector3(0, height - 0.02, hd), Vector3(width + 1.05, 0.12, 0.16), trim)
	builder.add_box("trim", Vector3(0, height - 0.02, -hd), Vector3(width + 1.05, 0.12, 0.16), trim)


static func _windows_on_face(builder: Builder, face: int, width: float, depth: float, wall_height: float, floors: int, glass: Color, trim: Color, columns: int, ground_door := true, window_scale := 0.58) -> void:
	var length := width if face <= 1 else depth
	var usable := length - 1.6
	var spacing := usable / float(maxi(columns, 1))
	var floor_height := wall_height / float(maxi(floors, 1))
	var window_h := minf(1.75, floor_height * window_scale)
	var window_w := minf(spacing * 0.62, 1.7)
	for floor_index in floors:
		for column in columns:
			if floor_index == 0 and ground_door and face == 0 and column == columns / 2:
				continue
			var offset := -usable * 0.5 + spacing * (float(column) + 0.5)
			var y := floor_height * (float(floor_index) + 0.55)
			var center: Vector3
			var normal: Vector3
			var right: Vector3
			var up := Vector3.UP
			if face == 0:
				center = Vector3(offset, y, depth * 0.5 + 0.035)
				normal = Vector3.BACK
				right = Vector3.RIGHT
			elif face == 1:
				center = Vector3(offset, y, -depth * 0.5 - 0.035)
				normal = Vector3.FORWARD
				right = Vector3.LEFT
			elif face == 2:
				center = Vector3(width * 0.5 + 0.035, y, offset)
				normal = Vector3.RIGHT
				right = Vector3.BACK
			else:
				center = Vector3(-width * 0.5 - 0.035, y, offset)
				normal = Vector3.LEFT
				right = Vector3.FORWARD
			builder.add_face("glass", center, right, up, window_w * 0.5, window_h * 0.5, normal, glass)
			builder.add_box("trim", center - up * (window_h * 0.5 + 0.06) - normal * 0.02, Vector3(window_w + 0.22, 0.09, 0.14) if face <= 1 else Vector3(0.14, 0.09, window_w + 0.22), trim)
			builder.add_box("trim", center + up * (window_h * 0.5 + 0.05) - normal * 0.02, Vector3(window_w + 0.18, 0.06, 0.1) if face <= 1 else Vector3(0.1, 0.06, window_w + 0.18), trim)
			builder.add_box("trim", center - normal * 0.03, Vector3(0.06, window_h, 0.08) if face <= 1 else Vector3(0.08, window_h, 0.06), trim)


static func _add_door(builder: Builder, width: float, depth: float, door_width: float, door_height: float, trim: Color, glass: Color, offset_x := 0.0, canopy := true) -> void:
	var z := depth * 0.5
	builder.add_face("glass", Vector3(offset_x, door_height * 0.5 + 0.12, z + 0.045), Vector3.RIGHT, Vector3.UP, door_width * 0.5, door_height * 0.5, Vector3.BACK, glass)
	builder.add_box("trim", Vector3(offset_x, door_height * 0.5 + 0.12, z + 0.02), Vector3(door_width + 0.28, door_height, 0.1), trim)
	builder.add_box("glass", Vector3(offset_x, door_height * 0.5 + 0.12, z + 0.09), Vector3(door_width, door_height, 0.04), glass)
	builder.add_box("trim", Vector3(offset_x, 0.06, z + 0.55), Vector3(door_width + 0.9, 0.12, 1.1), trim.darkened(0.2))
	builder.add_box("trim", Vector3(offset_x, 0.18, z + 0.9), Vector3(door_width + 1.2, 0.12, 0.6), trim.darkened(0.12))
	if canopy:
		builder.add_box("trim", Vector3(offset_x, door_height + 0.55, z + 0.55), Vector3(door_width + 1.3, 0.14, 1.2), trim)
		builder.add_box("trim", Vector3(offset_x - door_width * 0.5 - 0.45, (door_height + 0.55) * 0.5, z + 1.02), Vector3(0.1, door_height + 0.55, 0.1), trim)
		builder.add_box("trim", Vector3(offset_x + door_width * 0.5 + 0.45, (door_height + 0.55) * 0.5, z + 1.02), Vector3(0.1, door_height + 0.55, 0.1), trim)


static func _cottage(builder: Builder, width: float, depth: float, height: float, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_gable_roof(builder, width, depth, height, maxf(2.2, width * 0.26), wall, roof, trim)
	_add_door(builder, width, depth, 1.5, 2.2, trim, glass)
	_windows_on_face(builder, 0, width, depth, height, 1, glass, trim, 3, true, 0.52)
	_windows_on_face(builder, 1, width, depth, height, 1, glass, trim, 2, false, 0.52)
	_windows_on_face(builder, 2, width, depth, height, 1, glass, trim, 2, false, 0.52)
	_windows_on_face(builder, 3, width, depth, height, 1, glass, trim, 1, false, 0.52)
	builder.add_box("roof", Vector3(width * 0.28, height + 1.4, -depth * 0.18), Vector3(0.65, 2.0, 0.65), trim.darkened(0.12))
	builder.add_box("roof", Vector3(width * 0.28, height + 2.42, -depth * 0.18), Vector3(0.85, 0.16, 0.85), trim)
	# Porch posts and a small gable over the door.
	builder.add_box("trim", Vector3(0, 1.35, depth * 0.5 + 1.15), Vector3(0.16, 2.7, 0.16), trim)
	builder.add_box("trim", Vector3(-2.4, 1.35, depth * 0.5 + 1.15), Vector3(0.16, 2.7, 0.16), trim)
	builder.add_box("trim", Vector3(2.4, 1.35, depth * 0.5 + 1.15), Vector3(0.16, 2.7, 0.16), trim)
	builder.add_box("roof", Vector3(0, 2.85, depth * 0.5 + 0.55), Vector3(5.4, 0.18, 1.7), roof)
	# Flower beds either side of the door.
	for sign_value in [-1.0, 1.0]:
		builder.add_box("trim", Vector3(sign_value * 2.8, 0.18, depth * 0.5 + 0.68), Vector3(1.4, 0.24, 0.55), Color("7c8f5a"))


static func _townhouse(builder: Builder, width: float, depth: float, height: float, floors: int, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_flat_roof(builder, width, depth, height, wall, trim, roof)
	var floor_height := height / float(floors)
	for floor_index in range(1, floors):
		builder.add_box("trim", Vector3(0, floor_height * float(floor_index), depth * 0.5 + 0.04), Vector3(width, 0.12, 0.12), trim)
	# A two-storey bay window on the front.
	var bay_w := width * 0.52
	var bay_d := 0.55
	var bay_h := floor_height * 2.0 + 0.3
	var bay_center := Vector3(-width * 0.12, floor_height + bay_h * 0.5, depth * 0.5 + bay_d * 0.5)
	builder.add_box("walls", bay_center, Vector3(bay_w, bay_h, bay_d), wall.lightened(0.05))
	builder.add_box("roof", bay_center + Vector3(0, bay_h * 0.5 + 0.12, 0), Vector3(bay_w + 0.35, 0.24, bay_d + 0.35), roof)
	for floor_index in [0, 1]:
		var y := floor_height * (float(floor_index) + 0.55)
		builder.add_face("glass", Vector3(bay_center.x, y, depth * 0.5 + bay_d + 0.03), Vector3.RIGHT, Vector3.UP, bay_w * 0.38, 1.0, Vector3.BACK, glass)
	builder.add_face("glass", Vector3(bay_center.x + bay_w * 0.5 + 0.03, floor_height * 1.55, depth * 0.5 + bay_d * 0.5), Vector3.BACK, Vector3.UP, bay_d * 0.3, 1.0, Vector3.RIGHT, glass)
	_add_door(builder, width, depth, 1.2, 2.25, trim, glass, width * 0.34, true)
	_windows_on_face(builder, 0, width, depth, height, floors, glass, trim, 2, true, 0.5)
	_windows_on_face(builder, 1, width, depth, height, floors, glass, trim, 3, false, 0.5)
	_windows_on_face(builder, 2, width, depth, height, floors, glass, trim, 2, false, 0.5)
	_windows_on_face(builder, 3, width, depth, height, floors, glass, trim, 1, false, 0.5)


static func _apartment(builder: Builder, width: float, depth: float, height: float, floors: int, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_flat_roof(builder, width, depth, height, wall, trim, roof)
	var floor_height := height / float(floors)
	# Stair core accent on the right side.
	builder.add_box("trim", Vector3(width * 0.5 - 1.0, height * 0.5, depth * 0.5 + 0.06), Vector3(1.9, height, 0.12), trim)
	# Balconies on the front, one pair per floor.
	for floor_index in range(1, floors):
		var y := floor_height * float(floor_index)
		for sign_value in [-1.0, 1.0]:
			var bx: float = sign_value * width * 0.24
			builder.add_box("trim", Vector3(bx, y + 0.14, depth * 0.5 + 0.66), Vector3(3.8, 0.18, 1.3), trim.lightened(0.18))
			builder.add_box("glass", Vector3(bx, y + 0.78, depth * 0.5 + 1.27), Vector3(3.6, 1.05, 0.06), glass.lightened(0.15))
			builder.add_box("trim", Vector3(bx, y + 1.32, depth * 0.5 + 1.27), Vector3(3.9, 0.08, 0.1), trim)
			for side in [-1.0, 1.0]:
				builder.add_box("trim", Vector3(bx + side * 1.85, y + 0.78, depth * 0.5 + 1.27), Vector3(0.08, 1.05, 0.1), trim)
	_windows_on_face(builder, 0, width, depth, height, floors, glass, trim, 4, false, 0.5)
	_windows_on_face(builder, 1, width, depth, height, floors, glass, trim, 3, false, 0.5)
	for face in [2, 3]:
		_windows_on_face(builder, face, width, depth, height, floors, glass, trim, 2, false, 0.5)
	_add_door(builder, width, depth, 1.7, 2.4, trim, glass, 0.0, true)
	# Roof stair core and water tank.
	builder.add_box("walls", Vector3(-width * 0.18, height + 1.4, -depth * 0.18), Vector3(3.0, 2.8, 3.0), wall.darkened(0.05))
	builder.add_box("roof", Vector3(-width * 0.18, height + 2.86, -depth * 0.18), Vector3(3.3, 0.16, 3.3), roof)
	builder.add_cylinder("trim", Vector3(width * 0.26, height + 1.4, -depth * 0.2), 1.0, 2.2, 10, trim.lightened(0.2))


static func _shop(builder: Builder, width: float, depth: float, height: float, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_flat_roof(builder, width, depth, height, wall, trim, roof)
	# Sign band and big display windows.
	builder.add_box("trim", Vector3(0, height - 0.55, depth * 0.5 + 0.16), Vector3(width - 0.6, 0.75, 0.28), trim)
	for sign_value in [-1.0, 1.0]:
		var cx: float = sign_value * width * 0.23
		builder.add_face("glass", Vector3(cx, 1.55, depth * 0.5 + 0.04), Vector3.RIGHT, Vector3.UP, width * 0.18, 1.15, Vector3.BACK, glass)
		builder.add_box("trim", Vector3(cx, 0.35, depth * 0.5 + 0.1), Vector3(width * 0.38, 0.18, 0.16), trim)
		builder.add_box("trim", Vector3(cx, 2.72, depth * 0.5 + 0.1), Vector3(width * 0.38, 0.12, 0.12), trim)
	# Striped awning above the shop windows.
	for i in 6:
		var stripe_w := (width - 0.8) / 6.0
		var x := -width * 0.5 + 0.4 + stripe_w * (float(i) + 0.5)
		var c := trim if i % 2 == 0 else wall.lightened(0.35)
		builder.add_quad("roof", Vector3(x - stripe_w * 0.5, 3.05, depth * 0.5 + 0.05), Vector3(x + stripe_w * 0.5, 3.05, depth * 0.5 + 0.05), Vector3(x + stripe_w * 0.5, 2.62, depth * 0.5 + 1.35), Vector3(x - stripe_w * 0.5, 2.62, depth * 0.5 + 1.35), Vector3(0, 0.6, 0.8), c)
	builder.add_box("trim", Vector3(0, 2.6, depth * 0.5 + 1.36), Vector3(width - 0.7, 0.08, 0.08), trim.darkened(0.2))
	_add_door(builder, width, depth, 1.4, 2.25, trim, glass, 0.0, false)
	_windows_on_face(builder, 1, width, depth, height, 1, glass, trim, 2, false, 0.5)
	_windows_on_face(builder, 2, width, depth, height, 1, glass, trim, 1, false, 0.5)
	_windows_on_face(builder, 3, width, depth, height, 1, glass, trim, 1, false, 0.5)
	builder.add_box("roof", Vector3(width * 0.25, height + 0.55, -depth * 0.2), Vector3(1.3, 0.8, 1.0), trim)


static func _office(builder: Builder, width: float, depth: float, height: float, floors: int, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	var lower_floors := maxi(floors - 2, 2)
	var lower_height := height * 0.78
	var upper_height := height - lower_height
	builder.add_box("walls", Vector3(0, lower_height * 0.5, 0), Vector3(width, lower_height, depth), wall)
	builder.add_box("walls", Vector3(0, lower_height + upper_height * 0.5, 0), Vector3(width * 0.72, upper_height, depth * 0.72), wall.lightened(0.04))
	_add_flat_roof(builder, width * 0.72, depth * 0.72, height, wall, trim, roof)
	# Curtain wall: glass panels with mullions and spandrels.
	var floor_height := lower_height / float(lower_floors)
	for floor_index in lower_floors:
		var y := floor_height * (float(floor_index) + 0.55)
		for face in 4:
			var length := width if face <= 1 else depth
			var columns := 4 if length > 9.0 else 3
			var usable := length - 1.2
			var spacing := usable / float(columns)
			for column in columns:
				var offset := -usable * 0.5 + spacing * (float(column) + 0.5)
				var center: Vector3
				var normal: Vector3
				var right: Vector3
				if face == 0:
					center = Vector3(offset, y, depth * 0.5 + 0.035)
					normal = Vector3.BACK
					right = Vector3.RIGHT
				elif face == 1:
					center = Vector3(offset, y, -depth * 0.5 - 0.035)
					normal = Vector3.FORWARD
					right = Vector3.LEFT
				elif face == 2:
					center = Vector3(width * 0.5 + 0.035, y, offset)
					normal = Vector3.RIGHT
					right = Vector3.BACK
				else:
					center = Vector3(-width * 0.5 - 0.035, y, offset)
					normal = Vector3.LEFT
					right = Vector3.FORWARD
				builder.add_face("glass", center, right, Vector3.UP, spacing * 0.40, floor_height * 0.30, normal, glass)
				builder.add_box("trim", center - normal * 0.02, Vector3(0.07, floor_height * 0.66, 0.09) if face <= 1 else Vector3(0.09, floor_height * 0.66, 0.07), trim.darkened(0.1))
		builder.add_box("trim", Vector3(0, floor_height * float(floor_index + 1), 0), Vector3(width + 0.1, 0.1, depth + 0.1), trim.darkened(0.18))
	# Lobby and entrance canopy.
	builder.add_box("glass", Vector3(0, 2.2, depth * 0.5 + 0.06), Vector3(width * 0.55, 4.2, 0.08), glass.lightened(0.2))
	_add_door(builder, width, depth, 2.2, 2.7, trim, glass, 0.0, true)
	# Rooftop equipment and antenna.
	builder.add_box("trim", Vector3(width * 0.16, height + 0.75, -depth * 0.16), Vector3(2.4, 1.2, 2.0), trim)
	builder.add_cylinder("trim", Vector3(-width * 0.16, height + 3.0, -depth * 0.16), 0.12, 6.0, 6, trim.darkened(0.2))
	builder.add_box("trim", Vector3(0, lower_height + 0.1, depth * 0.5 + 0.1), Vector3(width * 0.75, 0.16, 0.2), trim.lightened(0.2))


static func _retail(builder: Builder, width: float, depth: float, height: float, floors: int, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_flat_roof(builder, width, depth, height, wall, trim, roof)
	# Skylight strips on the roof.
	for i in 4:
		builder.add_box("glass", Vector3(-width * 0.3 + float(i) * width * 0.2, height + 0.32, 0), Vector3(width * 0.12, 0.12, depth * 0.55), glass.lightened(0.2))
	# Ground-floor storefront and canopy.
	for i in 3:
		var cx := -width * 0.3 + float(i) * width * 0.3
		builder.add_face("glass", Vector3(cx, 1.8, depth * 0.5 + 0.04), Vector3.RIGHT, Vector3.UP, width * 0.11, 1.6, Vector3.BACK, glass)
	builder.add_box("trim", Vector3(0, 3.75, depth * 0.5 + 0.05), Vector3(width - 0.5, 0.55, 0.2), trim)
	builder.add_box("trim", Vector3(0, 3.55, depth * 0.5 + 0.9), Vector3(width * 0.8, 0.14, 1.8), trim.lightened(0.2))
	_add_door(builder, width, depth, 2.0, 2.5, trim, glass, 0.0, false)
	_windows_on_face(builder, 0, width, depth, height, floors, glass, trim, 5, true, 0.5)
	_windows_on_face(builder, 1, width, depth, height, floors, glass, trim, 4, false, 0.5)
	for face in [2, 3]:
		_windows_on_face(builder, face, width, depth, height, floors, glass, trim, 2, false, 0.5)
	builder.add_box("roof", Vector3(-width * 0.28, height + 0.55, -depth * 0.22), Vector3(1.6, 0.8, 1.2), trim)


static func _factory(builder: Builder, width: float, depth: float, height: float, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	# Sawtooth roof: four glazed north lights with solid back walls.
	var bays := 4
	var bay_w := width / float(bays)
	var rise := 2.1
	for i in bays:
		var x0 := -width * 0.5 + bay_w * float(i)
		var x1 := x0 + bay_w
		var eave := height
		var peak := height + rise
		# Sloped glass roof.
		builder.add_quad("glass", Vector3(x0, peak, -depth * 0.5 - 0.2), Vector3(x1, eave, -depth * 0.5 - 0.2), Vector3(x1, eave, depth * 0.5 + 0.2), Vector3(x0, peak, depth * 0.5 + 0.2), Vector3(-rise, bay_w, 0).normalized(), glass.lightened(0.05))
		# Vertical north-light face.
		builder.add_quad("walls", Vector3(x1, eave, -depth * 0.5 - 0.2), Vector3(x1, peak, -depth * 0.5 - 0.2), Vector3(x1, peak, depth * 0.5 + 0.2), Vector3(x1, eave, depth * 0.5 + 0.2), Vector3.RIGHT, wall.darkened(0.1))
		builder.add_box("trim", Vector3((x0 + x1) * 0.5, peak + 0.02, 0), Vector3(bay_w, 0.12, depth + 0.5), roof.darkened(0.15))
	builder.add_box("trim", Vector3(0, height + 0.08, depth * 0.5 + 0.2), Vector3(width + 0.4, 0.16, 0.2), trim)
	# Tall chimney at the back corner.
	var chimney_x := width * 0.5 - 1.4
	var chimney_z := -depth * 0.5 + 1.4
	builder.add_cylinder("trim", Vector3(chimney_x, 9.0, chimney_z), 0.85, 18.0, 12, Color("8f6a55"))
	builder.add_cylinder("roof", Vector3(chimney_x, 18.15, chimney_z), 1.0, 0.3, 12, Color("4d4a45"))
	for band_y in [6.0, 10.0, 14.0]:
		builder.add_cylinder("trim", Vector3(chimney_x, band_y, chimney_z), 0.92, 0.22, 12, Color("d8d2c4"))
	# Loading doors and office annex.
	for sign_value in [-1.0, 1.0]:
		var door_x: float = sign_value * width * 0.22
		builder.add_box("trim", Vector3(door_x, 2.1, depth * 0.5 + 0.08), Vector3(3.2, 4.2, 0.16), trim)
		builder.add_box("roof", Vector3(door_x, 2.1, depth * 0.5 + 0.17), Vector3(3.0, 4.0, 0.05), roof.lightened(0.12))
		for slat in 6:
			builder.add_box("trim", Vector3(door_x, 0.5 + float(slat) * 0.68, depth * 0.5 + 0.2), Vector3(3.0, 0.05, 0.05), trim.lightened(0.2))
	builder.add_box("walls", Vector3(-width * 0.5 + 2.4, 2.4, depth * 0.5 + 0.9), Vector3(4.6, 4.8, 1.9), wall.lightened(0.08))
	builder.add_box("roof", Vector3(-width * 0.5 + 2.4, 4.85, depth * 0.5 + 0.9), Vector3(4.9, 0.18, 2.2), roof)
	builder.add_box("glass", Vector3(-width * 0.5 + 2.4, 2.9, depth * 0.5 + 1.87), Vector3(2.8, 1.3, 0.06), glass)
	_add_door(builder, width, depth, 1.4, 2.3, trim, glass, -width * 0.5 + 2.4, true)
	_windows_on_face(builder, 0, width, depth, height, 1, glass, trim, 5, true, 0.34)
	_windows_on_face(builder, 1, width, depth, height, 1, glass, trim, 3, false, 0.34)


static func _warehouse(builder: Builder, width: float, depth: float, height: float, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_gable_roof(builder, width, depth, height, 2.3, wall, roof, trim)
	# Wall ribs.
	var ribs := int(width / 2.2)
	for i in ribs:
		var x := -width * 0.5 + (float(i) + 0.5) * (width / float(ribs))
		builder.add_box("trim", Vector3(x, height * 0.5, depth * 0.5 + 0.035), Vector3(0.1, height - 0.2, 0.08), trim.lightened(0.18))
	# Loading dock: platform, roller doors, bumpers.
	builder.add_box("trim", Vector3(0, 0.55, depth * 0.5 + 0.85), Vector3(width * 0.55, 1.1, 1.9), trim.lightened(0.05))
	for sign_value in [-1.0, 1.0]:
		var door_x: float = sign_value * width * 0.2
		builder.add_box("roof", Vector3(door_x, 3.0, depth * 0.5 + 0.08), Vector3(4.4, 4.2, 0.14), roof.lightened(0.1))
		for slat in 5:
			builder.add_box("trim", Vector3(door_x, 1.25 + float(slat) * 0.82, depth * 0.5 + 0.18), Vector3(4.2, 0.06, 0.06), trim.lightened(0.22))
		builder.add_box("trim", Vector3(door_x - 2.3, 0.45, depth * 0.5 + 1.8), Vector3(0.45, 0.7, 0.35), Color("3f4747"))
	builder.add_box("glass", Vector3(width * 0.38, 2.8, depth * 0.5 + 0.06), Vector3(1.6, 1.1, 0.08), glass)
	_add_door(builder, width, depth, 1.3, 2.2, trim, glass, -width * 0.38, true)
	# Roof vents.
	for sign_value in [-1.0, 1.0]:
		builder.add_cylinder("trim", Vector3(sign_value * width * 0.28, height + 1.55, -depth * 0.12), 0.45, 1.2, 8, trim.lightened(0.1))
	_windows_on_face(builder, 2, width, depth, height, 1, glass, trim, 1, false, 0.3)
	_windows_on_face(builder, 3, width, depth, height, 1, glass, trim, 1, false, 0.3)


static func _workshop(builder: Builder, width: float, depth: float, height: float, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_flat_roof(builder, width, depth, height, wall, trim, roof)
	# Roll-up workshop door.
	builder.add_box("roof", Vector3(-width * 0.18, 2.0, depth * 0.5 + 0.07), Vector3(3.8, 4.0, 0.14), roof.lightened(0.12))
	for slat in 5:
		builder.add_box("trim", Vector3(-width * 0.18, 0.45 + float(slat) * 0.78, depth * 0.5 + 0.16), Vector3(3.6, 0.05, 0.05), trim.lightened(0.2))
	# Office annex with a small pitched roof.
	builder.add_box("walls", Vector3(width * 0.24, 1.9, depth * 0.5 + 0.45), Vector3(4.2, 3.8, 1.4), wall.lightened(0.08))
	builder.add_quad("roof", Vector3(width * 0.24 - 2.3, 3.9, depth * 0.5 + 0.45), Vector3(width * 0.24 + 2.3, 3.9, depth * 0.5 + 0.45), Vector3(width * 0.24 + 2.3, 4.35, depth * 0.5 - 0.5), Vector3(width * 0.24 - 2.3, 4.35, depth * 0.5 - 0.5), Vector3(0, 0.5, 0.8), roof)
	builder.add_face("glass", Vector3(width * 0.24, 2.2, depth * 0.5 + 1.16), Vector3.RIGHT, Vector3.UP, 1.6, 1.0, Vector3.BACK, glass)
	_add_door(builder, width, depth, 1.3, 2.3, trim, glass, width * 0.24, true)
	# Ventilation and a small silo.
	builder.add_box("trim", Vector3(0, height + 0.6, -depth * 0.18), Vector3(1.8, 0.9, 1.4), trim)
	builder.add_cylinder("trim", Vector3(-width * 0.36, 3.4, -depth * 0.34), 0.85, 6.8, 10, Color("a7a99f"))
	builder.add_cylinder("roof", Vector3(-width * 0.36, 6.95, -depth * 0.34), 0.9, 0.25, 10, roof)
	_windows_on_face(builder, 1, width, depth, height, 1, glass, trim, 2, false, 0.34)
	_windows_on_face(builder, 2, width, depth, height, 1, glass, trim, 1, false, 0.34)


static func _school(builder: Builder, width: float, depth: float, height: float, floors: int, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_gable_roof(builder, width, depth, height, 2.4, wall, roof, trim)
	# Central entrance tower.
	var tower_w := 4.6
	var tower_d := 3.6
	var tower_h := height + 4.2
	var tower_z := depth * 0.5 - tower_d * 0.5 + 0.12
	builder.add_box("walls", Vector3(0, tower_h * 0.5, tower_z), Vector3(tower_w, tower_h, tower_d), wall.lightened(0.06))
	builder.add_box("roof", Vector3(0, tower_h + 0.12, tower_z), Vector3(tower_w + 0.4, 0.3, tower_d + 0.4), roof.darkened(0.08))
	builder.add_box("trim", Vector3(0, tower_h - 0.4, depth * 0.5 + 0.14), Vector3(tower_w + 0.5, 0.35, 0.16), trim)
	# Clock face on the tower.
	builder.add_disc_facing("trim", Vector3(0, height + 2.6, depth * 0.5 + 0.15), 0.95, Vector3.BACK, 16, Color("f2efe6"))
	builder.add_box("trim", Vector3(0, height + 2.6, depth * 0.5 + 0.21), Vector3(0.1, 0.6, 0.05), trim.darkened(0.2))
	builder.add_box("trim", Vector3(0.18, height + 2.6, depth * 0.5 + 0.21), Vector3(0.4, 0.08, 0.05), trim.darkened(0.2))
	_add_door(builder, width, depth, 2.2, 2.6, trim, glass, 0.0, true)
	# Long window rows and two side wings.
	_windows_on_face(builder, 0, width, depth, height, floors, glass, trim, 7, true, 0.5)
	_windows_on_face(builder, 1, width, depth, height, floors, glass, trim, 7, false, 0.5)
	for face in [2, 3]:
		_windows_on_face(builder, face, width, depth, height, floors, glass, trim, 3, false, 0.5)
	# Flagpole.
	builder.add_cylinder("trim", Vector3(-width * 0.38, 4.8, depth * 0.5 + 1.2), 0.06, 9.6, 6, Color("c9c9c4"))
	builder.add_quad("trim", Vector3(-width * 0.38, 8.4, depth * 0.5 + 1.2), Vector3(-width * 0.38 + 1.8, 8.4, depth * 0.5 + 1.2), Vector3(-width * 0.38 + 1.8, 7.3, depth * 0.5 + 1.2), Vector3(-width * 0.38, 7.3, depth * 0.5 + 1.2), Vector3.BACK, Color("b85a4b"))


static func _hospital(builder: Builder, width: float, depth: float, height: float, floors: int, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_flat_roof(builder, width, depth, height, wall, trim, roof)
	_windows_on_face(builder, 0, width, depth, height, floors, glass, trim, 6, true, 0.55)
	_windows_on_face(builder, 1, width, depth, height, floors, glass, trim, 6, false, 0.55)
	for face in [2, 3]:
		_windows_on_face(builder, face, width, depth, height, floors, glass, trim, 3, false, 0.55)
	_add_door(builder, width, depth, 2.4, 2.6, trim, glass, 0.0, true)
	# Glass lobby and red cross sign on the front.
	builder.add_box("glass", Vector3(0, 2.4, depth * 0.5 + 0.08), Vector3(7.0, 4.8, 0.12), glass.lightened(0.2))
	var cross_y := height * 0.72
	builder.add_box("roof", Vector3(0, cross_y, depth * 0.5 + 0.16), Vector3(0.7, 3.2, 0.12), Color("c94f45"))
	builder.add_box("roof", Vector3(0, cross_y, depth * 0.5 + 0.16), Vector3(2.4, 0.7, 0.12), Color("c94f45"))
	# Helipad on the roof.
	var pad_y := height + 0.95
	builder.add_disc("trim", Vector3(0, pad_y, 0), 3.2, 24, Color("6b7d82"))
	builder.add_box("roof", Vector3(0, pad_y + 0.04, 0), Vector3(0.25, 0.04, 2.4), Color("f0efe8"))
	builder.add_box("roof", Vector3(-0.75, pad_y + 0.04, 0), Vector3(0.25, 0.04, 1.2), Color("f0efe8"))
	builder.add_box("roof", Vector3(0.75, pad_y + 0.04, 0), Vector3(0.25, 0.04, 1.2), Color("f0efe8"))
	# Entrance canopy.
	builder.add_box("trim", Vector3(0, 4.2, depth * 0.5 + 1.4), Vector3(7.0, 0.2, 2.8), trim)
	for sign_value in [-1.0, 1.0]:
		builder.add_box("trim", Vector3(sign_value * 3.2, 2.2, depth * 0.5 + 1.4), Vector3(0.18, 4.1, 0.18), trim)


static func _townhall(builder: Builder, width: float, depth: float, height: float, floors: int, wall: Color, trim: Color, roof: Color, glass: Color) -> void:
	builder.add_box("walls", Vector3(0, height * 0.5, 0), Vector3(width, height, depth), wall)
	_add_flat_roof(builder, width, depth, height, wall, trim, roof)
	for floor_index in floors:
		builder.add_box("trim", Vector3(0, height / float(floors) * float(floor_index), depth * 0.5 + 0.04), Vector3(width, 0.14, 0.12), trim)
	# Portico with four stone columns and a pediment.
	var portico_depth := 2.6
	var column_z := depth * 0.5 + portico_depth * 0.55
	builder.add_box("trim", Vector3(0, 0.18, depth * 0.5 + portico_depth * 0.4), Vector3(width * 0.72, 0.35, portico_depth), trim)
	for i in 4:
		var x := -width * 0.28 + float(i) * (width * 0.56 / 3.0)
		builder.add_cylinder("trim", Vector3(x, 3.3, column_z), 0.32, 6.2, 10, wall.lightened(0.12))
		builder.add_box("trim", Vector3(x, 6.55, column_z), Vector3(0.9, 0.24, 0.9), trim.lightened(0.2))
		builder.add_box("trim", Vector3(x, 0.25, column_z), Vector3(0.8, 0.2, 0.8), trim.lightened(0.2))
	builder.add_box("trim", Vector3(0, 6.85, depth * 0.5 + portico_depth * 0.3), Vector3(width * 0.78, 0.5, portico_depth * 1.3), trim.lightened(0.1))
	builder.add_triangle("roof", Vector3(-width * 0.39, 7.1, depth * 0.5 + portico_depth * 0.3), Vector3(width * 0.39, 7.1, depth * 0.5 + portico_depth * 0.3), Vector3(0, 9.0, depth * 0.5 + portico_depth * 0.3), Vector3.BACK, roof)
	_add_door(builder, width, depth, 2.2, 2.7, trim, glass, 0.0, false)
	_windows_on_face(builder, 0, width, depth, height, floors, glass, trim, 4, true, 0.55)
	_windows_on_face(builder, 1, width, depth, height, floors, glass, trim, 3, false, 0.55)
	_windows_on_face(builder, 2, width, depth, height, floors, glass, trim, 2, false, 0.55)
	_windows_on_face(builder, 3, width, depth, height, floors, glass, trim, 2, false, 0.55)
	# Clock tower and dome.
	var tower_w := 3.8
	builder.add_box("walls", Vector3(0, (height + 4.0) * 0.5, -depth * 0.1), Vector3(tower_w, height + 4.0, tower_w), wall.lightened(0.04))
	builder.add_box("trim", Vector3(0, height + 0.15, -depth * 0.1), Vector3(tower_w + 0.5, 0.3, tower_w + 0.5), trim)
	builder.add_box("trim", Vector3(0, height + 4.05, depth * 0.5 - depth * 0.1 - 0.1), Vector3(tower_w + 0.2, 0.25, tower_w + 0.2), trim)
	builder.add_disc_facing("trim", Vector3(0, height + 2.6, -depth * 0.1 + tower_w * 0.5 + 0.08), 0.9, Vector3.BACK, 16, Color("f2efe6"))
	builder.add_box("trim", Vector3(0, height + 2.6, -depth * 0.1 + tower_w * 0.5 + 0.16), Vector3(0.08, 0.55, 0.05), trim.darkened(0.25))
	builder.add_box("trim", Vector3(0.15, height + 2.6, -depth * 0.1 + tower_w * 0.5 + 0.16), Vector3(0.35, 0.07, 0.05), trim.darkened(0.25))
	builder.add_cylinder("roof", Vector3(0, height + 5.1, -depth * 0.1), tower_w * 0.5, 2.0, 8, roof)
	builder.add_cylinder("trim", Vector3(0, height + 6.15, -depth * 0.1), 0.08, 2.0, 6, trim.darkened(0.2))


static func _add_preview_markers(builder: Builder, width: float, depth: float) -> void:
	_add_ring(builder, width + 1.0, depth + 1.0, 0.1, 0.08, Color.WHITE)
	# Entrance arrow.
	var z := depth * 0.5 + 1.1
	builder.add_box("trim", Vector3(0, 0.12, z), Vector3(1.5, 0.08, 0.25), Color.WHITE)
	builder.add_triangle("trim", Vector3(-0.55, 0.0, z + 0.12), Vector3(0.55, 0.0, z + 0.12), Vector3(0.0, 0.0, z + 0.9), Vector3.UP, Color.WHITE)
	builder.add_triangle("trim", Vector3(-0.55, 0.08, z + 0.12), Vector3(0.0, 0.08, z + 0.9), Vector3(0.55, 0.08, z + 0.12), Vector3.UP, Color.WHITE)
