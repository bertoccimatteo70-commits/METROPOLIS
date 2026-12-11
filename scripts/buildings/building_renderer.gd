class_name BuildingRenderer
extends Node3D
## Draws committed buildings in streamed tiles. Each tile is one mesh with up
## to five surfaces (walls, roof, glass, trim, foundation), so a whole district
## is a small number of draw calls instead of one node per building.

const PREVIEW_VALID := Color(0.24, 0.95, 0.58, 0.42)
const PREVIEW_INVALID := Color(1.0, 0.28, 0.22, 0.46)
const SELECTION_COLOR := Color(1.0, 0.72, 0.30, 0.95)

var _network: BuildingNetwork = null
var _terrain: CityTerrain = null
var _materials: Dictionary = {}
var _preview_valid: StandardMaterial3D
var _preview_invalid: StandardMaterial3D
var _selection_material: StandardMaterial3D
var _tile_arrays: Dictionary = {}
var _tiles: Dictionary = {}
var _preview_parts: Array[MeshInstance3D] = []
var _selection: MeshInstance3D = null
var _built_triangles := 0


func _ready() -> void:
	_ensure_materials()
	set_process(false)


func _ensure_materials() -> void:
	if not _materials.is_empty():
		return
	_materials = {
		"walls": _layer_material(0.88, 0.0),
		"roof": _layer_material(0.76, 0.02),
		"glass": _layer_material(0.18, 0.22),
		"trim": _layer_material(0.62, 0.03),
		"foundation": _layer_material(0.96, 0.0),
	}
	_preview_valid = _preview_material(PREVIEW_VALID)
	_preview_invalid = _preview_material(PREVIEW_INVALID)
	_selection_material = _preview_material(SELECTION_COLOR)
	_selection_material.no_depth_test = true


func _layer_material(roughness: float, metallic: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = roughness
	material.metallic = metallic
	material.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	return material


func _preview_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.albedo_color = color
	material.no_depth_test = false
	return material


func setup(terrain: CityTerrain) -> void:
	_terrain = terrain


func set_network(network: BuildingNetwork) -> void:
	_network = network
	rebuild()


func rebuild() -> void:
	_ensure_materials()
	clear_preview()
	clear_selection()
	for key in _tiles:
		var tile: MeshInstance3D = _tiles[key]
		if is_instance_valid(tile):
			tile.queue_free()
	_tiles.clear()
	_tile_arrays.clear()
	_built_triangles = 0
	if _network == null or _terrain == null:
		return
	var origin := Vector2(-float(_terrain.map_width) * 0.5, -float(_terrain.map_height) * 0.5)
	var tiles := BuildingGeometry.build_tiles(_network.instances, float(_terrain.chunk_size), origin)
	for key in tiles:
		var layers: Dictionary = tiles[key]
		var arrays_by_layer := {}
		var triangles := 0
		for layer in BuildingGeometry.LAYERS:
			var surface: BuildingGeometry.Surface = layers[layer]
			if surface == null or surface.is_empty():
				continue
			arrays_by_layer[layer] = surface.to_arrays()
			triangles += surface.indices.size() / 3
		if arrays_by_layer.is_empty():
			continue
		_tile_arrays[key] = arrays_by_layer
		_built_triangles += triangles


func update_visibility(chunks: Array[Vector2i]) -> void:
	var wanted: Dictionary = {}
	for key in chunks:
		wanted[key] = true
		if not _tiles.has(key) and _tile_arrays.has(key):
			_tiles[key] = _create_tile(key)
	for key in _tiles.keys():
		if not wanted.has(key):
			var tile: MeshInstance3D = _tiles[key]
			if is_instance_valid(tile):
				tile.queue_free()
			_tiles.erase(key)


func _create_tile(key: Vector2i) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var arrays_by_layer: Dictionary = _tile_arrays[key]
	var surface_index := 0
	for layer in BuildingGeometry.LAYERS:
		if not arrays_by_layer.has(layer):
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays_by_layer[layer])
		mesh.surface_set_material(surface_index, _materials[layer])
		surface_index += 1
	var instance := MeshInstance3D.new()
	instance.name = "BuildingTile_%d_%d" % [key.x, key.y]
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	instance.visibility_range_end = 500.0
	add_child(instance)
	return instance


func show_preview(parts: Array, valid: bool) -> void:
	clear_preview()
	for arrays in parts:
		if not arrays is Array or arrays.is_empty():
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _preview_valid if valid else _preview_invalid)
		var instance := MeshInstance3D.new()
		instance.name = "BuildingPreview"
		instance.mesh = mesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.visibility_range_end = 900.0
		add_child(instance)
		_preview_parts.append(instance)


func has_preview() -> bool:
	return not _preview_parts.is_empty()


func clear_preview() -> void:
	for part in _preview_parts:
		if is_instance_valid(part):
			part.queue_free()
	_preview_parts.clear()


func show_selection(instance_data) -> void:
	clear_selection()
	var arrays := BuildingGeometry.build_selection(instance_data)
	if arrays.is_empty():
		return
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, _selection_material)
	_selection = MeshInstance3D.new()
	_selection.name = "BuildingSelection"
	_selection.mesh = mesh
	_selection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_selection.visibility_range_end = 900.0
	add_child(_selection)


func clear_selection() -> void:
	if _selection != null and is_instance_valid(_selection):
		_selection.queue_free()
	_selection = null


func set_layer_visible(visible_state: bool) -> void:
	visible = visible_state
	if not visible_state:
		clear_preview()
		clear_selection()


func get_visible_tile_count() -> int:
	return _tiles.size()


func get_built_tile_count() -> int:
	return _tile_arrays.size()


func get_triangle_count() -> int:
	return _built_triangles


func get_draw_call_estimate() -> int:
	var calls := 0
	for key in _tiles:
		var tile: MeshInstance3D = _tiles[key]
		if is_instance_valid(tile) and tile.mesh != null:
			calls += tile.mesh.get_surface_count()
	return calls
