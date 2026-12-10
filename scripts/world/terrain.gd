class_name CityTerrain
extends Node3D
## Chunked procedural terrain. The height field comes from TerrainGenerator;
## this node turns it into a small number of chunk meshes, a few frames at a
## time, so a new map never freezes the game.

signal generation_started(seed_value: int)
signal generation_progress(percent: int)
signal generation_finished(seed_value: int, width: int, height: int)

const TERRAIN_SHADER := preload("res://shaders/terrain.gdshader")

@export var map_width := 64
@export var map_height := 64
@export var chunk_size := 16
@export var seed_value := 123456
@export var water_level := 0.0
@export var chunks_per_frame := 3

var generator := TerrainGenerator.new()

var _material: ShaderMaterial
var _height_texture: ImageTexture
var _chunks_root: Node3D
var _chunks: Array[MeshInstance3D] = []
var _generation_id := 0
var _generating := false


func _ready() -> void:
	_chunks_root = Node3D.new()
	_chunks_root.name = "Chunks"
	add_child(_chunks_root)
	_build_material()


func _build_material() -> void:
	_material = ShaderMaterial.new()
	_material.shader = TERRAIN_SHADER
	# Code-set uniforms do not pass through source_color, so the sRGB palette
	# is linearized before it reaches the shader.
	_material.set_shader_parameter("grass_light", _srgb("5f8f4b"))
	_material.set_shader_parameter("grass_dark", _srgb("3d6234"))
	_material.set_shader_parameter("dry_grass", _srgb("8b8252"))
	_material.set_shader_parameter("sand", _srgb("c7b486"))
	_material.set_shader_parameter("seabed", _srgb("4d6047"))
	_material.set_shader_parameter("rock", _srgb("68685d"))
	_material.set_shader_parameter("grid_color", _srgb("1b2b1d"))
	_material.set_shader_parameter("grid_opacity", 0.22)
	_material.set_shader_parameter("water_level", water_level)


func _srgb(hex: String) -> Color:
	return Color(hex).srgb_to_linear()


## Rebuilds the map. Chunks are created over several frames; the old map stays
## hidden until the new one is ready.
func generate(new_seed: int) -> void:
	_generation_id += 1
	var token := _generation_id
	_generating = true
	seed_value = new_seed
	generation_started.emit(seed_value)
	generation_progress.emit(0)

	generator.configure(map_width, map_height, seed_value, water_level)
	generator.generate()
	_height_texture = generator.build_height_texture()

	var old_chunks := _chunks
	for chunk in old_chunks:
		chunk.visible = false

	var new_chunks: Array[MeshInstance3D] = []
	var columns := int(ceil(float(map_width) / float(chunk_size)))
	var rows := int(ceil(float(map_height) / float(chunk_size)))
	var total := columns * rows
	var done := 0

	for cz in rows:
		for cx in columns:
			if token != _generation_id or not is_inside_tree():
				for chunk in new_chunks:
					chunk.queue_free()
				for chunk in old_chunks:
					chunk.visible = true
				return
			new_chunks.append(_create_chunk(cx, cz))
			done += 1
			generation_progress.emit(int(100.0 * done / total))
			if done % maxi(chunks_per_frame, 1) == 0:
				await get_tree().process_frame

	for chunk in old_chunks:
		chunk.queue_free()
	_chunks = new_chunks
	_generating = false
	generation_finished.emit(seed_value, map_width, map_height)


func _create_chunk(chunk_x: int, chunk_z: int) -> MeshInstance3D:
	var mesh := _build_chunk_mesh(chunk_x, chunk_z)
	var instance := MeshInstance3D.new()
	instance.name = "Chunk_%02d_%02d" % [chunk_x, chunk_z]
	instance.mesh = mesh
	instance.material_override = _material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	instance.set_meta("center", mesh.get_aabb().get_center())
	_chunks_root.add_child(instance)
	return instance


func _build_chunk_mesh(chunk_x: int, chunk_z: int) -> ArrayMesh:
	var start_x := chunk_x * chunk_size
	var start_z := chunk_z * chunk_size
	var cells_x := mini(chunk_size, map_width - start_x)
	var cells_z := mini(chunk_size, map_height - start_z)
	if cells_x <= 0 or cells_z <= 0:
		return ArrayMesh.new()

	var stride := cells_x + 1
	var half_w := float(map_width) * 0.5
	var half_h := float(map_height) * 0.5
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(stride * (cells_z + 1))
	normals.resize(stride * (cells_z + 1))

	var row_stride := map_width + 1
	for z in cells_z + 1:
		for x in cells_x + 1:
			var gx := start_x + x
			var gz := start_z + z
			var index := z * stride + x
			vertices[index] = Vector3(-half_w + gx, generator.heights[gz * row_stride + gx], -half_h + gz)
			normals[index] = _normal_at(gx, gz)

	for z in cells_z:
		for x in cells_x:
			var i := z * stride + x
			# Clockwise when seen from above: front faces point up.
			indices.append_array([i, i + 1, i + stride + 1, i, i + stride + 1, i + stride])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _normal_at(gx: int, gz: int) -> Vector3:
	var row := map_width + 1
	var xm := maxi(gx - 1, 0)
	var xp := mini(gx + 1, map_width)
	var zm := maxi(gz - 1, 0)
	var zp := mini(gz + 1, map_height)
	var hl := generator.heights[gz * row + xm]
	var hr := generator.heights[gz * row + xp]
	var hd := generator.heights[zm * row + gx]
	var hu := generator.heights[zp * row + gx]
	return Vector3(hl - hr, 2.0, hd - hu).normalized()


## Height in world space. The map is centered on the origin.
func get_height_at(world_x: float, world_z: float) -> float:
	var gx := world_x + float(map_width) * 0.5
	var gz := world_z + float(map_height) * 0.5
	return generator.get_height(gx, gz)


## Rise per metre. 0 is flat; above 0.5 is a steep slope.
func get_slope_at(world_x: float, world_z: float) -> float:
	var e := 0.75
	var dx := get_height_at(world_x + e, world_z) - get_height_at(world_x - e, world_z)
	var dz := get_height_at(world_x, world_z + e) - get_height_at(world_x, world_z - e)
	return Vector2(dx, dz).length() / (2.0 * e)


func get_heightmap_texture() -> ImageTexture:
	return _height_texture


func get_map_size() -> Vector2i:
	return Vector2i(map_width, map_height)


func is_generating() -> bool:
	return _generating


func get_chunk_count() -> int:
	return _chunks.size()


## Hides chunks that are outside the camera reach. For 64 x 64 every chunk
## stays visible; the rule matters when the map grows.
func update_visibility(target: Vector3, view_size: float) -> void:
	var reach := view_size * 1.4 + float(chunk_size) * 1.5
	for chunk in _chunks:
		var center: Vector3 = chunk.get_meta("center", Vector3.ZERO)
		chunk.visible = absf(center.x - target.x) <= reach and absf(center.z - target.z) <= reach


## Center of a cell in world space. Available for future placement systems.
func grid_to_world(cell: Vector2i) -> Vector3:
	var half := Vector2(map_width, map_height) * 0.5
	var x := -half.x + (cell.x + 0.5)
	var z := -half.y + (cell.y + 0.5)
	return Vector3(x, get_height_at(x, z), z)
