extends Node3D
## The 64 x 64 island. One cell is one metre. The grid is drawn by a shader so
## it stays crisp at every zoom level and needs no textures.

const TERRAIN_SHADER := preload("res://shaders/terrain.gdshader")

@export var grid_size := 64
@export var cell_size := 1.0
@export var cliff_depth := 2.4


func _ready() -> void:
	_build()


## Center of a cell in world space. Available for future placement systems.
func grid_to_world(cell: Vector2i) -> Vector3:
	var half := grid_size * 0.5
	return Vector3(
		-half + (cell.x + 0.5) * cell_size,
		0.0,
		-half + (cell.y + 0.5) * cell_size
	)


func _build() -> void:
	var half := grid_size * 0.5 * cell_size

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()

	for z in grid_size:
		for x in grid_size:
			var x0 := -half + x * cell_size
			var z0 := -half + z * cell_size
			var x1 := x0 + cell_size
			var z1 := z0 + cell_size
			var base := vertices.size()
			vertices.append(Vector3(x0, 0.0, z0))
			vertices.append(Vector3(x1, 0.0, z0))
			vertices.append(Vector3(x1, 0.0, z1))
			vertices.append(Vector3(x0, 0.0, z1))
			for i in 4:
				normals.append(Vector3.UP)
			indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	var top_arrays := []
	top_arrays.resize(Mesh.ARRAY_MAX)
	top_arrays[Mesh.ARRAY_VERTEX] = vertices
	top_arrays[Mesh.ARRAY_NORMAL] = normals
	top_arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, top_arrays)

	var top_material := ShaderMaterial.new()
	top_material.shader = TERRAIN_SHADER
	top_material.set_shader_parameter("grid_extent", half)
	top_material.set_shader_parameter("cell_size", cell_size)
	# Set the palette from code so Godot converts these sRGB colours to linear.
	top_material.set_shader_parameter("grass_a", Color("2f5b37"))
	top_material.set_shader_parameter("grass_b", Color("3a6b42"))
	top_material.set_shader_parameter("shore_color", Color("a08a5e"))
	top_material.set_shader_parameter("line_color", Color("16241b"))
	top_material.set_shader_parameter("line_opacity", 0.4)
	top_material.set_shader_parameter("major_opacity", 0.55)
	mesh.surface_set_material(0, top_material)

	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _build_cliff(half))
	var cliff_material := StandardMaterial3D.new()
	cliff_material.albedo_color = Color("293029")
	cliff_material.roughness = 1.0
	mesh.surface_set_material(1, cliff_material)

	var instance := MeshInstance3D.new()
	instance.name = "TerrainMesh"
	instance.mesh = mesh
	add_child(instance)


func _build_cliff(half: float) -> Array:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var depth := -cliff_depth

	var sides := [
		[Vector3(-half, 0.0, -half), Vector3(half, 0.0, -half), Vector3(0.0, 0.0, -1.0)],
		[Vector3(half, 0.0, half), Vector3(-half, 0.0, half), Vector3(0.0, 0.0, 1.0)],
		[Vector3(-half, 0.0, half), Vector3(-half, 0.0, -half), Vector3(-1.0, 0.0, 0.0)],
		[Vector3(half, 0.0, -half), Vector3(half, 0.0, half), Vector3(1.0, 0.0, 0.0)],
	]
	for side in sides:
		var a: Vector3 = side[0]
		var b: Vector3 = side[1]
		var normal: Vector3 = side[2]
		var base := vertices.size()
		vertices.append(a)
		vertices.append(b)
		vertices.append(Vector3(b.x, depth, b.z))
		vertices.append(Vector3(a.x, depth, a.z))
		for i in 4:
			normals.append(normal)
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
