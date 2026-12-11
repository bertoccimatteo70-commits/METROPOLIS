class_name CityTerrain
extends Node3D
## Chunked procedural terrain with camera-driven streaming.
##
## The height field is generated once per map. Chunk meshes are created only
## while they are near the camera, and freed again when the camera moves away.
## That keeps a 64, 128, 256 or larger map responsive without changing the
## terrain data or the camera controls.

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
@export var stream_margin_chunks := 2.0
@export var unload_margin_chunks := 4.0

var generator := TerrainGenerator.new()
var base_heights := PackedFloat32Array()

var _material: ShaderMaterial
var _height_texture: ImageTexture
var _chunks_root: Node3D
var _slots: Array[ChunkSlot] = []
var _build_queue: Array[ChunkSlot] = []
var _columns := 0
var _rows := 0
var _total_chunks := 0
var _loaded_count := 0
var _generation_id := 0
var _generating := false
var _initial_total := 0
var _initial_remaining := 0
var _stream_focus := Vector3.ZERO
var _stream_size := 54.0
var _sort_focus := Vector3.ZERO


class ChunkSlot:
	var x: int
	var z: int
	var center := Vector3.ZERO
	var instance: MeshInstance3D = null
	var loaded := false
	var queued := false


func _ready() -> void:
	_chunks_root = Node3D.new()
	_chunks_root.name = "Chunks"
	add_child(_chunks_root)
	_build_material()
	set_process(true)


func _build_material() -> void:
	_material = ShaderMaterial.new()
	_material.shader = TERRAIN_SHADER
	# Colors are set from code so the source_color hint converts sRGB to linear.
	_material.set_shader_parameter("grass_light", _srgb("5f8f4b"))
	_material.set_shader_parameter("grass_dark", _srgb("3d6234"))
	_material.set_shader_parameter("dry_grass", _srgb("8b8252"))
	_material.set_shader_parameter("sand", _srgb("c7b486"))
	_material.set_shader_parameter("seabed", _srgb("4d6047"))
	_material.set_shader_parameter("rock", _srgb("68685d"))
	_material.set_shader_parameter("grid_color", _srgb("1b2b1d"))
	_material.set_shader_parameter("grid_opacity", 0.14)
	_material.set_shader_parameter("water_level", water_level)
	_material.set_shader_parameter("detail_normal", _build_detail_normal())


## A small procedural normal map gives the ground a surface instead of a flat
## plastic color. It is generated locally, so there is no downloaded asset.
func _build_detail_normal() -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = 991
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.045
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 4
	noise.fractal_gain = 0.55
	var texture := NoiseTexture2D.new()
	texture.width = 256
	texture.height = 256
	texture.seamless = true
	texture.as_normal_map = true
	texture.bump_strength = 2.2
	texture.noise = noise
	return texture


## Code-set uniforms do not pass through the source_color conversion, so the
## sRGB palette is linearized here before it reaches the shader.
func _srgb(hex: String) -> Color:
	return Color(hex).srgb_to_linear()


func _process(_delta: float) -> void:
	if _build_queue.is_empty():
		return
	var budget := maxi(chunks_per_frame, 1)
	var built := 0
	while built < budget and not _build_queue.is_empty():
		var slot: ChunkSlot = _build_queue.pop_front()
		slot.queued = false
		if slot.loaded:
			continue
		# A queued chunk can become obsolete while the camera keeps moving.
		if not _generating and not _inside_radius(slot, _stream_focus, _unload_radius(_stream_size)):
			continue
		_load_chunk(slot)
		built += 1
		if _generating:
			_initial_remaining = maxi(_initial_remaining - 1, 0)
			var done := _initial_total - _initial_remaining
			generation_progress.emit(clampi(int(100.0 * done / maxi(_initial_total, 1)), 0, 100))


## Rebuilds the map from a seed. The old map stays visible until the chunks
## around the camera are ready; only those chunks are built during startup.
func generate(new_seed: int, focus := Vector3.ZERO, view_size := 54.0) -> void:
	_generation_id += 1
	var token := _generation_id
	_generating = true
	seed_value = new_seed
	_stream_focus = focus
	_stream_size = view_size
	generation_started.emit(seed_value)
	generation_progress.emit(0)

	generator.configure(map_width, map_height, seed_value, water_level)
	generator.generate()
	base_heights = generator.heights.duplicate()
	_height_texture = generator.build_height_texture()

	var old_root := _chunks_root
	if old_root != null:
		old_root.name = "OldChunks"

	_columns = int(ceil(float(map_width) / float(chunk_size)))
	_rows = int(ceil(float(map_height) / float(chunk_size)))
	_build_slots()

	var new_root := Node3D.new()
	new_root.name = "Chunks"
	add_child(new_root)
	_chunks_root = new_root

	var wanted := _desired_slots(_stream_focus, _stream_size)
	_initial_total = wanted.size()
	_initial_remaining = _initial_total
	_enqueue(wanted, _stream_focus)
	generation_progress.emit(0)

	while _initial_remaining > 0 and token == _generation_id and is_inside_tree():
		await get_tree().process_frame

	if token != _generation_id:
		new_root.queue_free()
		return

	if old_root != null:
		old_root.queue_free()
	_generating = false
	generation_progress.emit(100)
	generation_finished.emit(seed_value, map_width, map_height)


func _build_slots() -> void:
	_slots.clear()
	_build_queue.clear()
	_total_chunks = _columns * _rows
	_loaded_count = 0
	var half_w := float(map_width) * 0.5
	var half_h := float(map_height) * 0.5
	for cz in _rows:
		for cx in _columns:
			var slot := ChunkSlot.new()
			slot.x = cx
			slot.z = cz
			var cells_x := mini(chunk_size, map_width - cx * chunk_size)
			var cells_z := mini(chunk_size, map_height - cz * chunk_size)
			var min_x := -half_w + cx * chunk_size
			var min_z := -half_h + cz * chunk_size
			slot.center = Vector3(min_x + cells_x * 0.5, water_level, min_z + cells_z * 0.5)
			_slots.append(slot)


func _load_chunk(slot: ChunkSlot) -> void:
	var mesh := _build_chunk_mesh(slot.x, slot.z)
	var instance := MeshInstance3D.new()
	instance.name = "Chunk_%02d_%02d" % [slot.x, slot.z]
	instance.mesh = mesh
	instance.material_override = _material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_chunks_root.add_child(instance)
	slot.instance = instance
	slot.loaded = true
	_loaded_count += 1


func _unload_chunk(slot: ChunkSlot) -> void:
	if slot.instance != null:
		slot.instance.queue_free()
		slot.instance = null
	if slot.loaded:
		_loaded_count = maxi(_loaded_count - 1, 0)
	slot.loaded = false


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
	var tangents := PackedFloat32Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	vertices.resize(stride * (cells_z + 1))
	normals.resize(vertices.size())
	tangents.resize(vertices.size() * 4)
	colors.resize(vertices.size())
	uvs.resize(vertices.size())

	var row_stride := map_width + 1
	for z in cells_z + 1:
		for x in cells_x + 1:
			var gx := start_x + x
			var gz := start_z + z
			var index := z * stride + x
			var height := generator.heights[gz * row_stride + gx]
			vertices[index] = Vector3(-half_w + gx, height, -half_h + gz)
			var normal := _normal_at(gx, gz)
			normals[index] = normal
			var tangent := Vector3(1.0, 0.0, 0.0)
			tangent = tangent - normal * normal.dot(tangent)
			if tangent.length_squared() < 0.0001:
				tangent = Vector3(0.0, 0.0, 1.0)
			tangent = tangent.normalized()
			tangents[index * 4] = tangent.x
			tangents[index * 4 + 1] = tangent.y
			tangents[index * 4 + 2] = tangent.z
			tangents[index * 4 + 3] = -1.0
			colors[index] = Color(_ao_at(gx, gz), 0.0, 0.0, 1.0)
			uvs[index] = Vector2(gx, gz) * 0.22

	for z in cells_z:
		for x in cells_x:
			var i := z * stride + x
			# Front faces must wind clockwise when seen from above in Godot.
			indices.append_array([i, i + 1, i + stride + 1, i, i + stride + 1, i + stride])

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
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


## Baked ambient occlusion from the local height field. Valleys and concave
## slopes get a darker vertex color; ridges stay open and bright.
func _ao_at(gx: int, gz: int) -> float:
	var row := map_width + 1
	var center := generator.heights[gz * row + gx]
	var total := 0.0
	var count := 0
	for oz in [-2, 0, 2]:
		for ox in [-2, 0, 2]:
			if ox == 0 and oz == 0:
				continue
			var sx := clampi(gx + ox, 0, map_width)
			var sz := clampi(gz + oz, 0, map_height)
			total += generator.heights[sz * row + sx]
			count += 1
	var average := total / float(maxi(count, 1))
	var concavity := clampf((average - center) * 0.24, 0.0, 0.7)
	return clampf(1.0 - concavity, 0.45, 1.0)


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


## Restores the generated height field, then flattens the ground under every
## road and junction. Loaded chunks that the edit touched are rebuilt in
## place. The height texture is rebuilt too, so water depth stays correct.
func regrade_from_base(strokes: Array) -> Array[Vector2i]:
	var touched: Dictionary = {}
	if base_heights.is_empty() or base_heights.size() != generator.heights.size():
		return []
	generator.heights = base_heights.duplicate()
	for stroke in strokes:
		if not stroke is Dictionary:
			continue
		_apply_grade_stroke(stroke, touched)
	var result: Array[Vector2i] = []
	for key in touched:
		result.append(key)
		var slot := _slot_at(key.x, key.y)
		if slot != null and slot.loaded:
			_refresh_slot_mesh(slot)
	_height_texture = generator.build_height_texture()
	return result


func _apply_grade_stroke(stroke: Dictionary, touched: Dictionary) -> void:
	var kind := String(stroke.get("kind", "disc"))
	var blend := maxf(float(stroke.get("blend", 3.0)), 0.0)
	var half_width := 0.0
	var bbox := Rect2()
	var rect_half := Vector2.ZERO
	var rect_cos := 1.0
	var rect_sin := 0.0
	if kind == "path":
		var points: PackedVector2Array = stroke.get("points", PackedVector2Array())
		if points.size() < 2:
			return
		half_width = maxf(float(stroke.get("half", 4.0)), 0.1)
		var minimum := points[0]
		var maximum := points[0]
		for point in points:
			minimum = Vector2(minf(minimum.x, point.x), minf(minimum.y, point.y))
			maximum = Vector2(maxf(maximum.x, point.x), maxf(maximum.y, point.y))
		bbox = Rect2(minimum, maximum - minimum)
	elif kind == "rect":
		rect_half = Vector2(maxf(float(stroke.get("half_w", 4.0)), 0.1), maxf(float(stroke.get("half_d", 4.0)), 0.1))
		var rotation := float(stroke.get("rotation", 0.0))
		rect_cos = cos(rotation)
		rect_sin = sin(rotation)
		var center: Vector2 = stroke.get("center", Vector2.ZERO)
		var extent := Vector2(
			absf(rect_cos) * rect_half.x + absf(rect_sin) * rect_half.y,
			absf(rect_sin) * rect_half.x + absf(rect_cos) * rect_half.y
		)
		bbox = Rect2(center - extent, extent * 2.0)
	else:
		half_width = maxf(float(stroke.get("radius", 4.0)), 0.1)
		var center: Vector2 = stroke.get("center", Vector2.ZERO)
		bbox = Rect2(center - Vector2(half_width, half_width), Vector2(half_width, half_width) * 2.0)
	var pad := blend if kind == "rect" else half_width + blend
	var padded := bbox.grow(pad)
	var half_map := Vector2(float(map_width), float(map_height)) * 0.5
	var gx_min := clampi(floori(padded.position.x + half_map.x), 0, map_width)
	var gx_max := clampi(ceili(padded.end.x + half_map.x), 0, map_width)
	var gz_min := clampi(floori(padded.position.y + half_map.y), 0, map_height)
	var gz_max := clampi(ceili(padded.end.y + half_map.y), 0, map_height)
	if gx_max <= gx_min or gz_max <= gz_min:
		return
	# Mark the chunks that the padded footprint can touch, even if some
	# vertices end up with zero weight.
	var chunk_x0 := clampi(floori((padded.position.x + half_map.x) / float(chunk_size)), 0, _columns - 1)
	var chunk_x1 := clampi(floori((padded.end.x + half_map.x) / float(chunk_size)), 0, _columns - 1)
	var chunk_z0 := clampi(floori((padded.position.y + half_map.y) / float(chunk_size)), 0, _rows - 1)
	var chunk_z1 := clampi(floori((padded.end.y + half_map.y) / float(chunk_size)), 0, _rows - 1)
	for cz in range(chunk_z0, chunk_z1 + 1):
		for cx in range(chunk_x0, chunk_x1 + 1):
			touched[Vector2i(cx, cz)] = true
	var row := map_width + 1
	for gz in range(gz_min, gz_max + 1):
		var world_z := -half_map.y + float(gz)
		for gx in range(gx_min, gx_max + 1):
			var world_x := -half_map.x + float(gx)
			var point := Vector2(world_x, world_z)
			var distance := INF
			var target := 0.0
			var weight := 0.0
			if kind == "path":
				var points: PackedVector2Array = stroke["points"]
				var heights: PackedFloat32Array = stroke["heights"]
				for i in points.size() - 1:
					var a := points[i]
					var b := points[i + 1]
					var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
					var segment_distance := point.distance_to(closest)
					if segment_distance < distance:
						distance = segment_distance
						var segment := b - a
						var u := 0.0
						if segment.length_squared() > 0.000001:
							u = (closest - a).dot(segment) / segment.length_squared()
						target = lerpf(heights[i], heights[mini(i + 1, heights.size() - 1)], clampf(u, 0.0, 1.0))
				if distance >= half_width + blend:
					continue
				weight = 1.0 if distance <= half_width else 1.0 - smoothstep(half_width, half_width + blend, distance)
			elif kind == "rect":
				var center: Vector2 = stroke["center"]
				var offset := point - center
				var local := Vector2(offset.x * rect_cos + offset.y * rect_sin, -offset.x * rect_sin + offset.y * rect_cos)
				distance = maxf(absf(local.x) - rect_half.x, absf(local.y) - rect_half.y)
				target = float(stroke.get("height", 0.0))
				if distance >= blend:
					continue
				weight = 1.0 if distance <= 0.0 else 1.0 - smoothstep(0.0, blend, distance)
			else:
				var center: Vector2 = stroke["center"]
				target = float(stroke.get("height", 0.0))
				distance = point.distance_to(center)
				if distance >= half_width + blend:
					continue
				weight = 1.0 if distance <= half_width else 1.0 - smoothstep(half_width, half_width + blend, distance)
			if weight <= 0.0001:
				continue
			var index := gz * row + gx
			generator.heights[index] = clampf(lerpf(generator.heights[index], target, weight), TerrainGenerator.MIN_HEIGHT, TerrainGenerator.MAX_HEIGHT)


func _refresh_slot_mesh(slot: ChunkSlot) -> void:
	if slot.instance == null:
		return
	slot.instance.mesh = _build_chunk_mesh(slot.x, slot.z)


func get_base_height_at(world_x: float, world_z: float) -> float:
	if base_heights.is_empty():
		return 0.0
	var row := map_width + 1
	var gx := clampf(world_x + float(map_width) * 0.5, 0.0, float(map_width))
	var gz := clampf(world_z + float(map_height) * 0.5, 0.0, float(map_height))
	var x0 := int(gx)
	var z0 := int(gz)
	var x1 := mini(x0 + 1, map_width)
	var z1 := mini(z0 + 1, map_height)
	var tx := gx - x0
	var tz := gz - z0
	return lerpf(lerpf(base_heights[z0 * row + x0], base_heights[z0 * row + x1], tx),
		lerpf(base_heights[z1 * row + x0], base_heights[z1 * row + x1], tx), tz)


func get_map_size() -> Vector2i:
	return Vector2i(map_width, map_height)


func is_generating() -> bool:
	return _generating


func get_chunk_count() -> int:
	return _loaded_count


func get_total_chunk_count() -> int:
	return _total_chunks


func is_chunk_loaded(chunk_x: int, chunk_z: int) -> bool:
	var slot := _slot_at(chunk_x, chunk_z)
	return slot != null and slot.loaded


func get_loaded_chunk_coords() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for slot in _slots:
		if slot.loaded:
			result.append(Vector2i(slot.x, slot.z))
	return result


## Called by the city scene as the camera moves. Loads nearby chunks, keeps a
## hysteresis ring loaded, and frees chunks outside the unload radius.
func update_visibility(target: Vector3, view_size: float) -> void:
	_stream_focus = target
	_stream_size = view_size
	if _generating or _slots.is_empty():
		return

	var wanted := _desired_slots(target, view_size)
	var wanted_set: Dictionary = {}
	for slot in wanted:
		wanted_set[slot] = true

	var unload := _unload_radius(view_size)
	for slot in _slots:
		if slot.loaded and not wanted_set.has(slot):
			if not _inside_radius(slot, target, unload):
				_unload_chunk(slot)
		elif not slot.loaded and not slot.queued and wanted_set.has(slot):
			_enqueue_slot(slot)

	_sort_queue()


func _desired_slots(target: Vector3, view_size: float) -> Array[ChunkSlot]:
	var result: Array[ChunkSlot] = []
	var load_radius := _load_radius(view_size)
	for slot in _slots:
		if _inside_radius(slot, target, load_radius):
			result.append(slot)
	return result


func _enqueue(slots: Array[ChunkSlot], focus: Vector3) -> void:
	_sort_focus = focus
	for slot in slots:
		_enqueue_slot(slot)
	_sort_queue()


func _enqueue_slot(slot: ChunkSlot) -> void:
	if slot.loaded or slot.queued:
		return
	slot.queued = true
	_build_queue.append(slot)


func _sort_queue() -> void:
	if _build_queue.size() < 2:
		return
	_build_queue.sort_custom(_closer_than)


func _closer_than(a: ChunkSlot, b: ChunkSlot) -> bool:
	return a.center.distance_squared_to(_sort_focus) < b.center.distance_squared_to(_sort_focus)


func _load_radius(view_size: float) -> float:
	var aspect := _viewport_aspect()
	var half_diag := sqrt(view_size * view_size + view_size * aspect * view_size * aspect) * 0.5
	return half_diag + float(chunk_size) * (1.0 + stream_margin_chunks)


func _unload_radius(view_size: float) -> float:
	return _load_radius(view_size) + float(chunk_size) * unload_margin_chunks


func _inside_radius(slot: ChunkSlot, target: Vector3, radius: float) -> bool:
	var dx := slot.center.x - target.x
	var dz := slot.center.z - target.z
	return dx * dx + dz * dz <= radius * radius


func _viewport_aspect() -> float:
	if not is_inside_tree():
		return 1.0
	var size := get_viewport().get_visible_rect().size
	return maxf(size.x / maxf(size.y, 1.0), 0.4)


func _slot_at(chunk_x: int, chunk_z: int) -> ChunkSlot:
	if chunk_x < 0 or chunk_z < 0 or chunk_x >= _columns or chunk_z >= _rows:
		return null
	return _slots[chunk_z * _columns + chunk_x]


## Center of a cell in world space. Available for future placement systems.
func grid_to_world(cell: Vector2i) -> Vector3:
	var half := Vector2(map_width, map_height) * 0.5
	var x := -half.x + (cell.x + 0.5)
	var z := -half.y + (cell.y + 0.5)
	return Vector3(x, get_height_at(x, z), z)
