extends Node3D
## Scatters low-poly trees and rocks across the island with a fixed seed.

const TREE_COUNT := 150
const ROCK_COUNT := 46

@export var island_size := 60.0
@export var seed_value := 2024


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var trees := MultiMesh.new()
	trees.transform_format = MultiMesh.TRANSFORM_3D
	trees.use_colors = true
	trees.mesh = _make_tree_mesh()
	trees.instance_count = TREE_COUNT

	var placed := 0
	while placed < TREE_COUNT:
		var point := _random_point(rng, 26.0)
		if absf(point.x) > 26.0 or absf(point.z) > 26.0:
			continue
		var height := rng.randf_range(0.85, 1.35)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * height)
		trees.set_instance_transform(placed, Transform3D(basis, point))
		trees.set_instance_color(placed, _leaf_color(rng))
		placed += 1

	var props := MultiMeshInstance3D.new()
	props.name = "Trees"
	props.multimesh = trees
	props.material_override = SpatialMaterial.new()
	add_child(props)

	var rocks := MultiMesh.new()
	rocks.transform_format = MultiMesh.TRANSFORM_3D
	rocks.use_colors = true
	rocks.mesh = _make_rock_mesh()
	rocks.instance_count = ROCK_COUNT
	placed = 0
	while placed < ROCK_COUNT:
		var point := _random_point(rng, 26.0)
		if absf(point.x) > 26.0 or absf(point.z) > 26.0:
			continue
		var scale := rng.randf_range(0.5, 1.15)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(scale, scale * 0.7, scale))
		var offset := Vector3(0.0, scale * 0.18, 0.0)
		rocks.set_instance_transform(placed, Transform3D(basis, point + offset))
		rocks.set_instance_color(placed, _rock_color(rng))
		placed += 1

	var rocks_node := MultiMeshInstance3D.new()
	rocks_node.name = "Rocks"
	rocks_node.multimesh = rocks
	rocks_node.material_override = SpatialMaterial.new()
	add_child(rocks_node)


func _random_point(rng: RandomNumberGenerator, radius: float) -> Vector3:
	var point := Vector3(rng.randf_range(-radius, radius), 0.0, rng.randf_range(-radius, radius))
	point = point * 1.28
	point.x = clampf(point.x, -island_size * 0.5 + 3.0, island_size * 0.5 - 3.0)
	point.z = clampf(point.z, -island_size * 0.5 + 3.0, island_size * 0.5 - 3.0)
	point.y = 0.0
	return point


func _leaf_color(rng: RandomNumberGenerator) -> Color:
	var palettes := [
		Color(0.235, 0.549, 0.369),
		Color(0.169, 0.451, 0.318),
		Color(0.286, 0.588, 0.357),
	]
	return palettes[rng.randi_range(0, palettes.size() - 1)].srgb_to_linear()


func _rock_color(rng: RandomNumberGenerator) -> Color:
	var value := rng.randf_range(0.42, 0.6)
	return Color(value * 1.04, value * 1.02, value * 0.94).srgb_to_linear()


func _make_tree_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Trunk.
	st.set_color(Color(0.33, 0.235, 0.149).srgb_to_linear())
	st.set_normal(Vector3.UP)
	_cylinder(st, 0.16, 1.25, 4)

	# Two cone tiers of leaves.
	st.set_color(Color.WHITE)
	_cone(st, 1.05, 2.5, 3.1, 7)
	_cone(st, 0.7, 2.1, 2.2, 7)

	return st.commit()


func _make_rock_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var p0 := Vector3(0.0, 0.0, 0.0)
	var rings := 4
	var segments := 6
	var ring_points := []
	for ring in rings:
		var radius := 0.7 * (1.0 - ring / float(rings))
		var y := 0.22 * ring
		var points := PackedVector3Array()
		for s in segments:
			var angle := TAU * s / segments
			var jitter := rng.randf_range(0.82, 1.12)
			points.append(Vector3(cos(angle) * radius * jitter, y, sin(angle) * radius * jitter))
		ring_points.append(points)
	for ring in rings - 1:
		var lower: PackedVector3Array = ring_points[ring]
		var upper: PackedVector3Array = ring_points[ring + 1]
		for s in segments:
			var n := (s + 1) % segments
			st.set_color(Color.WHITE)
			_triangle(st, lower[s], lower[n], upper[n])
			_triangle(st, lower[s], upper[n], upper[s])
	st.set_color(Color.WHITE)
	for s in segments:
		var n := (s + 1) % segments
		_triangle(st, p0, ring_points[0][s], ring_points[0][n])
	return st.commit()


func _cylinder(st: SurfaceTool, radius: float, height: float, segments: int) -> void:
	for s in segments:
		var a0 := TAU * s / segments
		var a1 := TAU * (s + 1) / segments
		var bottom0 := Vector3(cos(a0) * radius, 0.0, sin(a0) * radius)
		var bottom1 := Vector3(cos(a1) * radius, 0.0, sin(a1) * radius)
		var top0 := Vector3(bottom0.x * 0.7, height, bottom0.z * 0.7)
		var top1 := Vector3(bottom1.x * 0.7, height, bottom1.z * 0.7)
		_triangle(st, bottom0, bottom1, top1)
		_triangle(st, bottom0, top1, top0)


func _cone(st: SurfaceTool, radius: float, height: float, base_y: float, segments: int) -> void:
	var apex := Vector3(0.0, height, 0.0)
	for s in segments:
		var a0 := TAU * s / segments
		var a1 := TAU * (s + 1) / segments
		var p0 := Vector3(cos(a0) * radius, base_y, sin(a0) * radius)
		var p1 := Vector3(cos(a1) * radius, base_y, sin(a1) * radius)
		_triangle(st, p0, p1, apex)


func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.set_normal((b - a).cross(c - a).normalized())
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)
