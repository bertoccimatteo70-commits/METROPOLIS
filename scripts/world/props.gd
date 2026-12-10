class_name CityProps
extends Node3D
## Trees, bushes, rocks and shore reeds placed on the height field. The counts
## scale with map area, so a 256 map is not an empty 64 map stretched out.
## Seven MultiMesh nodes keep the decoration to a small number of draw calls.

@export var tree_density := 0.032
@export var rock_density := 0.010
@export var bush_density := 0.018
@export var reed_density := 0.006
@export var clear_radius := 7.0
@export var seed_offset := 20261210

var _rng := RandomNumberGenerator.new()
var _forest := FastNoiseLite.new()
var _terrain: CityTerrain
var _occupied: Dictionary = {}


## Called by the city scene after each generation.
func rebuild(seed_value: int, terrain: Node3D) -> void:
	_terrain = terrain as CityTerrain
	for child in get_children():
		child.queue_free()
	if _terrain == null:
		return

	_rng.seed = seed_value + seed_offset
	_forest.seed = seed_value + 401
	_forest.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_forest.frequency = 0.055
	_occupied.clear()

	var area := _terrain.map_width * _terrain.map_height
	var tree_target := maxi(int(area * tree_density), 40)
	var rock_target := maxi(int(area * rock_density), 12)
	var bush_target := maxi(int(area * bush_density), 24)
	var reed_target := maxi(int(area * reed_density), 10)

	var trunks: Array[Transform3D] = []
	var broad_crowns: Array[Transform3D] = []
	var broad_colors: Array[Color] = []
	var pine_lower: Array[Transform3D] = []
	var pine_upper: Array[Transform3D] = []
	var pine_lower_colors: Array[Color] = []
	var pine_upper_colors: Array[Color] = []

	var broad_palette := [Color("4f945e"), Color("5aa36a"), Color("468557"), Color("64ad70"), Color("3f8452")]
	var pine_palette := [Color("3b7458"), Color("447f60"), Color("336a4f")]

	for i in tree_target:
		var spot := _find_spot(0.9, 0.55, true, 1.6)
		if spot == Vector3.INF:
			break
		_occupy(spot.x, spot.z)
		var s := _rng.randf_range(0.75, 1.35)
		var yaw := _rng.randf() * TAU
		trunks.append(Transform3D(
			Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)),
			Vector3(spot.x, spot.y + 0.4 * s, spot.z)
		))
		if _rng.randf() < 0.58:
			# Two offset crowns make a broadleaf canopy instead of one ball.
			var clusters := 2 if s < 1.1 else 3
			for cluster in clusters:
				var offset := Vector3(_rng.randf_range(-0.38, 0.38), 0.0, _rng.randf_range(-0.38, 0.38)) * s
				var crown_scale := Vector3(s, s * _rng.randf_range(0.82, 1.08), s) * _rng.randf_range(0.78, 1.0)
				broad_crowns.append(Transform3D(
					Basis(Vector3.UP, yaw + cluster).scaled(crown_scale),
					Vector3(spot.x, spot.y + (1.05 + cluster * 0.20) * s, spot.z) + offset
				))
				broad_colors.append((broad_palette[_rng.randi() % broad_palette.size()] as Color).srgb_to_linear())
		else:
			var pine_color: Color = pine_palette[_rng.randi() % pine_palette.size()]
			pine_lower.append(Transform3D(
				Basis(Vector3.UP, yaw).scaled(Vector3(s, s, s)),
				Vector3(spot.x, spot.y + 0.62 * s, spot.z)
			))
			pine_upper.append(Transform3D(
				Basis(Vector3.UP, yaw + 0.7).scaled(Vector3(s * 0.72, s * 0.72, s * 0.72)),
				Vector3(spot.x, spot.y + 1.48 * s, spot.z)
			))
			pine_lower_colors.append(pine_color.srgb_to_linear())
			pine_upper_colors.append(pine_color.lightened(0.08).srgb_to_linear())

	var bushes: Array[Transform3D] = []
	var bush_colors: Array[Color] = []
	var bush_palette := [Color("356b46"), Color("2d5d3d"), Color("417b4f")]
	for i in bush_target:
		var spot := _find_spot(1.0, 0.7, true, 0.9)
		if spot == Vector3.INF:
			break
		_occupy(spot.x, spot.z)
		var bs := _rng.randf_range(0.55, 1.05)
		bushes.append(Transform3D(
			Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(bs * 1.25, bs * 0.7, bs * 1.1)),
			Vector3(spot.x, spot.y + 0.22 * bs, spot.z)
		))
		bush_colors.append((bush_palette[_rng.randi() % bush_palette.size()] as Color).srgb_to_linear())

	var rocks: Array[Transform3D] = []
	var rock_colors: Array[Color] = []
	var rock_palette := [Color("8c9187"), Color("7d8279"), Color("9aa096"), Color("6d756b")]
	for i in rock_target:
		var spot := _find_spot(0.25, 0.9, false, 0.9)
		if spot == Vector3.INF:
			break
		_occupy(spot.x, spot.z)
		var rs := _rng.randf_range(0.5, 1.3)
		var rock_basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(rs * 1.3, rs * 0.7, rs * 1.1))
		rocks.append(Transform3D(rock_basis, Vector3(spot.x, spot.y + rs * 0.12, spot.z)))
		rock_colors.append((rock_palette[_rng.randi() % rock_palette.size()] as Color).srgb_to_linear())

	var reeds: Array[Transform3D] = []
	var reed_colors: Array[Color] = []
	var reed_palette := [Color("6f8a4a"), Color("849a55"), Color("5f7d43")]
	for i in reed_target:
		var spot := _find_spot(0.10, 0.22, false, 0.7, 0.85)
		if spot == Vector3.INF:
			break
		_occupy(spot.x, spot.z)
		var rs := _rng.randf_range(0.7, 1.35)
		reeds.append(Transform3D(
			Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(rs, rs, rs)),
			Vector3(spot.x, spot.y + 0.02, spot.z)
		))
		reed_colors.append((reed_palette[_rng.randi() % reed_palette.size()] as Color).srgb_to_linear())

	_add_multimesh("Trunks", _trunk_mesh(), trunks, [])
	_add_multimesh("BroadCrowns", _sphere_mesh(0.62, 1.0), broad_crowns, broad_colors)
	_add_multimesh("PineLower", _cone_mesh(0.72, 1.65), pine_lower, pine_lower_colors, true)
	_add_multimesh("PineUpper", _cone_mesh(0.48, 1.2), pine_upper, pine_upper_colors, true)
	_add_multimesh("Bushes", _sphere_mesh(0.42, 0.55), bushes, bush_colors, false)
	_add_multimesh("Rocks", _sphere_mesh(0.42, 0.7), rocks, rock_colors, true)
	_add_multimesh("Reeds", _reed_mesh(), reeds, reed_colors, false)


func _find_spot(min_height: float, max_slope: float, needs_forest: bool, spacing: float, max_height := 1000.0) -> Vector3:
	var size := _terrain.get_map_size()
	var limit := Vector2(size) * 0.5 - Vector2(2.5, 2.5)
	for attempt in 80:
		var x := _rng.randf_range(-limit.x, limit.x)
		var z := _rng.randf_range(-limit.y, limit.y)
		if Vector2(x, z).length() < clear_radius:
			continue
		var height := _terrain.get_height_at(x, z)
		if height < _terrain.water_level + min_height:
			continue
		if height > _terrain.water_level + max_height:
			continue
		if _terrain.get_slope_at(x, z) > max_slope:
			continue
		if needs_forest and _forest.get_noise_2d(x, z) < -0.2:
			continue
		if _is_free(x, z, spacing):
			return Vector3(x, height, z)
	return Vector3.INF


func _is_free(x: float, z: float, spacing: float) -> bool:
	var cell := _cell(x, z)
	for oz in range(-1, 2):
		for ox in range(-1, 2):
			var key := cell + Vector2i(ox, oz)
			if not _occupied.has(key):
				continue
			for point in _occupied[key]:
				if Vector2(x, z).distance_to(point) < spacing:
					return false
	return true


func _occupy(x: float, z: float) -> void:
	var key := _cell(x, z)
	if not _occupied.has(key):
		_occupied[key] = []
	_occupied[key].append(Vector2(x, z))


func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / 2.0), floori(z / 2.0))


func _add_multimesh(node_name: String, mesh: Mesh, transforms: Array[Transform3D], colors: Array[Color], shadows := true) -> void:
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
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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


## Three crossed blades without an alpha texture, so reeds stay sharp and
## cheap on web. The material is double-sided because the blades are flat.
func _reed_mesh() -> ArrayMesh:
	var material := _standard(Color.WHITE, true)
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for blade in 3:
		var angle := float(blade) * PI / 3.0
		var side := Vector3(cos(angle), 0.0, sin(angle)) * 0.09
		var base := float(vertices.size())
		vertices.append(-side)
		vertices.append(side)
		vertices.append(Vector3(0.0, 0.95, 0.0))
		for i in 3:
			normals.append(Vector3(0.0, 1.0, 0.0))
			colors.append(Color.WHITE)
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	return mesh
