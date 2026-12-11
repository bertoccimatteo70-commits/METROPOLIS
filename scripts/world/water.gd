class_name WaterSurface
extends MeshInstance3D
## Single water plane that reads the terrain height texture for its depth.
## It is sized once per map, so the water adds one draw call, not one per chunk.

var _material: ShaderMaterial


func _ready() -> void:
	visible = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var plane := mesh as PlaneMesh
	if plane != null:
		_material = plane.material as ShaderMaterial


## Called by the city scene when a generated map is ready.
## Road grading changes the terrain under the water shader. Swapping the
## texture keeps shallow water and foam aligned without rebuilding the plane.
func set_height_texture(heightmap: Texture2D) -> void:
	if _material == null or heightmap == null:
		return
	_material.set_shader_parameter("height_texture", heightmap)


func configure(width: int, height: int, level: float, heightmap: Texture2D) -> void:
	if _material == null:
		var material_plane := mesh as PlaneMesh
		if material_plane == null:
			return
		_material = material_plane.material as ShaderMaterial
	if _material == null or heightmap == null:
		return

	var plane := mesh as PlaneMesh
	var span := maxi(width, height)
	plane.size = Vector2(width + 240.0, height + 240.0)
	plane.subdivide_width = clampi(int(span / 5.0), 64, 192)
	plane.subdivide_depth = plane.subdivide_width
	position.y = level - 0.04

	_material.set_shader_parameter("height_texture", heightmap)
	_material.set_shader_parameter("map_size", Vector2(width, height))
	_material.set_shader_parameter("water_level", level)
	visible = true
