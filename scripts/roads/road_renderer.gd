class_name RoadRenderer
extends Node3D
## Draws the committed road network in streamed 16 m tiles.
##
## Geometry is rebuilt only when the network or the map changes. Every tile is
## one mesh with up to three surfaces (asphalt, sidewalk, paint), so the whole
## visible network is a small number of draw calls. Tiles follow the terrain
## chunk set, so roads and ground stream together.

const ROAD_SHADER := preload("res://shaders/road.gdshader")
const SIDEWALK_SHADER := preload("res://shaders/sidewalk.gdshader")
const PREVIEW_SHADER := preload("res://shaders/road_preview.gdshader")

var _network: RoadNetwork = null
var _terrain: CityTerrain = null
var _materials: Array = []
var _tile_arrays: Dictionary = {}
var _tiles: Dictionary = {}
var _preview_parts: Array[MeshInstance3D] = []
var _preview_material: ShaderMaterial
var _built_triangles := 0


func _ready() -> void:
	_materials = [_road_material(), _sidewalk_material(), _paint_material()]
	_preview_material = ShaderMaterial.new()
	_preview_material.shader = PREVIEW_SHADER
	# Roads are view-only for now. Day 4 will add the ground collision layer.
	set_process(false)


func setup(terrain: CityTerrain) -> void:
	_terrain = terrain


func set_network(network: RoadNetwork) -> void:
	_network = network
	rebuild()


func rebuild() -> void:
	clear_preview()
	for key in _tiles:
		var tile: MeshInstance3D = _tiles[key]
		tile.queue_free()
	_tiles.clear()
	_tile_arrays.clear()
	_built_triangles = 0
	if _network == null or _terrain == null:
		return
	var origin := Vector2(-float(_terrain.map_width) * 0.5, -float(_terrain.map_height) * 0.5)
	var surfaces := RoadGeometry.build_tiles(_network, float(_terrain.chunk_size), origin)
	for key in surfaces:
		var tile_surfaces: Dictionary = surfaces[key]
		var arrays_by_layer := {}
		var triangle_total := 0
		for layer in ["asphalt", "sidewalk", "markings"]:
			var surface: RoadGeometry.Surface = tile_surfaces[layer]
			if surface.is_empty():
				continue
			arrays_by_layer[layer] = surface.to_arrays()
			triangle_total += surface.indices.size() / 3
		if arrays_by_layer.is_empty():
			continue
		_tile_arrays[key] = arrays_by_layer
		_built_triangles += triangle_total
	# Instances are created lazily by update_visibility, so off-screen roads
	# never allocate meshes during a build.


func update_visibility(chunks: Array[Vector2i]) -> void:
	var wanted: Dictionary = {}
	for key in chunks:
		wanted[key] = true
		if not _tiles.has(key) and _tile_arrays.has(key):
			_tiles[key] = _create_tile(key)
	for key in _tiles.keys():
		if not wanted.has(key):
			var tile: MeshInstance3D = _tiles[key]
			tile.queue_free()
			_tiles.erase(key)


func _create_tile(key: Vector2i) -> MeshInstance3D:
	var mesh := ArrayMesh.new()
	var arrays_by_layer: Dictionary = _tile_arrays[key]
	var material_for := {"asphalt": 0, "sidewalk": 1, "markings": 2}
	var surface_index := 0
	for layer in ["asphalt", "sidewalk", "markings"]:
		if not arrays_by_layer.has(layer):
			continue
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays_by_layer[layer])
		mesh.surface_set_material(surface_index, _materials[int(material_for[layer])])
		surface_index += 1
	var instance := MeshInstance3D.new()
	instance.name = "RoadTile_%d_%d" % [key.x, key.y]
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	instance.visibility_range_end = 400.0
	add_child(instance)
	return instance


func _road_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = ROAD_SHADER
	return material


func _sidewalk_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SIDEWALK_SHADER
	return material


func _paint_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.86, 0.85, 0.79)
	material.roughness = 0.72
	material.metallic = 0.0
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


func show_preview(parts: Array, color: Color) -> void:
	clear_preview()
	_preview_material.set_shader_parameter("tint", color)
	for arrays in parts:
		if not arrays is Array or arrays.is_empty():
			continue
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _preview_material)
		var instance := MeshInstance3D.new()
		instance.name = "RoadPreview"
		instance.mesh = mesh
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(instance)
		_preview_parts.append(instance)


func clear_preview() -> void:
	for part in _preview_parts:
		if is_instance_valid(part):
			part.queue_free()
	_preview_parts.clear()


func set_layer_visible(visible_state: bool) -> void:
	visible = visible_state
	if not visible_state:
		clear_preview()


func get_visible_tile_count() -> int:
	return _tiles.size()


func get_triangle_count() -> int:
	return _built_triangles


func get_built_tile_count() -> int:
	return _tile_arrays.size()
