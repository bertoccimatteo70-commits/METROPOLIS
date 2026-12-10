extends Node3D
## Scattered low-poly trees and rocks. Decoration only; it keeps the first
## island readable and gives the isometric camera real depth cues.

@export var grid_size := 64
@export var tree_count := 110
@export var rock_count := 46
@export var clear_radius := 8.0
@export var random_seed := 20261210

var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = random_seed
	var occupied: Array[Vector2] = []

	var trunks: Array[Transform3D] = []
	var broad_crowns: Array[Transform3D] = []
	var broad_colors: Array[Color] = []
	var pine_crowns: Array[Transform3D] = []
	var pine_colors: Array[Color] = []

	var broad_palette := [Color("4f945e"), Color("5aa36a"), Color("468557"), Color("64ad70")]
	var pine_palette := [Color("3b7458"), Color("447f60"), Color("336a4f")]

	for i in tree_count:
		var spot := _find_spot(occupied)
		if spot == Vector2.INF:
			break
		occupied.append(spot)
		var s := _rng.randf_range(0.75, 1.35)
		var yaw := _rng.randf() * TAU
		trunks.append(Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)),
			Vector3(spot.x, 0.4 * s, spot.y)
		))
		if _rng.randf() < 0.55:
			var crown_scale := Vector3(s, s * _rng.randf_range(0.85, 1.15), s)
			broad_crowns.append(Transform3D(
				Basis(Vector3.UP, yaw * 0.5).scaled(crown_scale),
				Vector3(spot.x, 1.05 * s, spot.y)
			))
			broad_colors.append((broad_palette[_rng.randi() % broad_palette.size()] as Color).srgb_to_linear())
		else:
			pine_crowns.append(Transform3D(
				Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)),
				Vector3(spot.x, 1.35 * s, spot.y)
			))
			pine_colors.append((pine_palette[_rng.randi() % pine_palette.size()] as Color).srgb_to_linear())

	var rocks: Array[Transform3D] = []
	var rock_colors: Array[Color] = []
	var rock_palette := [Color("8c9187"), Color("7d8279"), Color("9aa096")]
	for i in rock_count:
		var spot := _find_spot(occupied)
		if spot == Vector2.INF:
			break
		occupied.append(spot)
		var rs := _rng.randf_range(0.5, 1.25)
		var rock_basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(rs * 1.3, rs * 0.7, rs * 1.1))
		rocks.append(Transform3D(rock_basis, Vector3(spot.x, rs * 0.1, spot.y)))
		rock_colors.append((rock_palette[_rng.randi() % rock_palette.size()] as Color).srgb_to_linear())

	_add_multimesh("Trunks", _trunk_mesh(), trunks, [])
	_add_multimesh("BroadCrowns", _sphere_mesh(0.62, 1.0), broad_crowns, broad_colors)
	_add_multimesh("PineCrowns", _cone_mesh(0.55, 1.5), pine_crowns, pine_colors)
	_add_multimesh("Rocks", _sphere_mesh(0.42, 0.7), rocks, rock_colors)


func _find_spot(occupied: Array[Vector2]) -> Vector2:
	var limit := grid_size * 0.5 - 2.5
	for attempt in 60:
		var spot := Vector2(_rng.randf_range(-limit, limit), _rng.randf_range(-limit, limit))
		if spot.length() < clear_radius:
			continue
		var free := true
		for other in occupied:
			if spot.distance_to(other) < 1.6:
				free = false
				break
		if free:
			return spot
	return Vector2.INF


func _add_multimesh(node_name: String, mesh: Mesh, transforms: Array[Transform3D], colors: Array[Color]) -> void:
	if transforms.is_empty():
		return
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = not colors.is_empty()
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		if not colors.is_empty():
			multimesh.set_instance_color(i, colors[i])

	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	add_child(instance)


func _standard(color: Color, use_vertex_color := false) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.92
	material.vertex_color_use_as_albedo = use_vertex_color
	return material


func _trunk_mesh() -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.06
	mesh.bottom_radius = 0.1
	mesh.height = 0.8
	mesh.radial_segments = 6
	mesh.rings = 1
	mesh.material = _standard(Color("5b4632"))
	return mesh


func _sphere_mesh(radius: float, height: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 7
	mesh.rings = 4
	mesh.material = _standard(Color.WHITE, true)
	return mesh


func _cone_mesh(radius: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.0
	mesh.bottom_radius = radius
	mesh.height = height
	mesh.radial_segments = 7
	mesh.rings = 1
	mesh.material = _standard(Color.WHITE, true)
	return mesh
