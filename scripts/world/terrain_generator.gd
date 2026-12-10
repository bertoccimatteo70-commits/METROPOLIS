class_name TerrainGenerator
extends RefCounted
## Pure height-field generator. It owns no nodes and no rendering resources,
## so the same data drives the chunk meshes, the props and the water shader.
##
## Heights are stored per grid vertex: (map_width + 1) * (map_height + 1).
## There is no fixed map size: every call uses the width and height in the
## city settings, and the chunk streamer builds only what the camera sees.

const MIN_HEIGHT := -6.0
const MAX_HEIGHT := 22.0
const HEIGHT_RANGE := 32.0
const HEIGHT_OFFSET := 8.0

var map_width := 64
var map_height := 64
var seed_value := 1
var water_level := 0.0

var heights := PackedFloat32Array()
var min_height := 0.0
var max_height := 0.0
var land_ratio := 0.0

var _hills: FastNoiseLite
var _detail: FastNoiseLite
var _ridges: FastNoiseLite
var _warp: FastNoiseLite
var _coast: FastNoiseLite
var _basins: FastNoiseLite


func configure(width: int, height: int, new_seed: int, new_water_level := 0.0) -> void:
	map_width = maxi(width, 8)
	map_height = maxi(height, 8)
	seed_value = new_seed
	water_level = new_water_level
	_setup_noise()


func _setup_noise() -> void:
	_hills = _make_noise(seed_value + 17, 0.05, 4, 0.52)
	_detail = _make_noise(seed_value + 71, 0.13, 2, 0.5)
	_ridges = _make_noise(seed_value + 131, 0.025, 3, 0.5)
	_warp = _make_noise(seed_value + 211, 0.04, 2, 0.5)
	_coast = _make_noise(seed_value + 307, 0.018, 3, 0.5)
	_basins = _make_noise(seed_value + 401, 0.035, 3, 0.5)


func _make_noise(noise_seed: int, frequency: float, octaves: int, gain: float) -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = noise_seed
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = frequency
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.fractal_lacunarity = 2.0
	noise.fractal_gain = gain
	return noise


## Fills the height grid. Returns the time spent in milliseconds.
func generate() -> int:
	var started := Time.get_ticks_msec()
	heights.resize((map_width + 1) * (map_height + 1))
	min_height = INF
	max_height = -INF
	var land_samples := 0
	for z in map_height + 1:
		for x in map_width + 1:
			var h := sample_height(float(x), float(z))
			heights[z * (map_width + 1) + x] = h
			min_height = minf(min_height, h)
			max_height = maxf(max_height, h)
			if h > water_level:
				land_samples += 1
	land_ratio = float(land_samples) / float(heights.size())
	return Time.get_ticks_msec() - started


## Continuous height in grid space. x = 0..map_width, z = 0..map_height.
## The same seed and size always return the same field.
func sample_height(x: float, z: float) -> float:
	var nx := (x / float(map_width)) * 2.0 - 1.0
	var nz := (z / float(map_height)) * 2.0 - 1.0

	# Domain warp keeps coastlines and hills from looking circular.
	var warp_x := _warp.get_noise_2d(x, z) * 0.17
	var warp_z := _warp.get_noise_2d(x + 173.0, z - 91.0) * 0.17
	var wx := absf(nx + warp_x)
	var wz := absf(nz + warp_z)

	# Rounded-square falloff: more usable land than a circle, still an island.
	var radius := pow(pow(wx, 4.0) + pow(wz, 4.0), 0.25)
	var coast_shift := _coast.get_noise_2d(x, z) * 0.055
	var inner := 0.47 + coast_shift
	var outer := 0.93 + coast_shift * 1.5
	var coast := 1.0 - smoothstep(inner, outer, radius)

	var hills := _hills.get_noise_2d(x, z)
	var detail := _detail.get_noise_2d(x, z)
	var ridge := maxf(0.0, _ridges.get_noise_2d(x, z))

	# The seed also changes the vertical character of the island.
	var height_bias := _coast.get_noise_2d(x * 0.22 + 47.0, z * 0.22 - 83.0)
	var land := 1.75 + hills * (2.7 + height_bias * 0.55) + detail * 0.45
	land += ridge * ridge * (8.0 + height_bias * 2.0)
	var height := lerpf(-3.8, land, coast)

	# Flatter, wider beaches read better than a hard height step at the water.
	var beach_band := 1.0 - smoothstep(0.05, 1.8, absf(height - 0.75))
	height = lerpf(height, 0.75, beach_band * 0.16)

	# Shallow inland basins can fill with water and become lakes.
	var basin := smoothstep(0.35, 0.72, _basins.get_noise_2d(x, z))
	var inland := smoothstep(1.5, 5.0, land) * coast
	height -= basin * inland * 2.2

	return clampf(height, MIN_HEIGHT, MAX_HEIGHT)


## Bilinear sample in grid space, clamped to the map.
func get_height(grid_x: float, grid_z: float) -> float:
	if heights.is_empty():
		return 0.0
	var gx := clampf(grid_x, 0.0, float(map_width))
	var gz := clampf(grid_z, 0.0, float(map_height))
	var x0 := int(gx)
	var z0 := int(gz)
	var x1 := mini(x0 + 1, map_width)
	var z1 := mini(z0 + 1, map_height)
	var tx := gx - x0
	var tz := gz - z0
	var row := map_width + 1
	var h00 := heights[z0 * row + x0]
	var h10 := heights[z0 * row + x1]
	var h01 := heights[z1 * row + x0]
	var h11 := heights[z1 * row + x1]
	return lerpf(lerpf(h00, h10, tx), lerpf(h01, h11, tx), tz)


## Encodes heights into an R8 texture. The water shader samples this to know
## the sea depth under every pixel. 0.125 m steps are enough for the visuals.
func build_height_texture() -> ImageTexture:
	var image := Image.create(map_width + 1, map_height + 1, true, Image.FORMAT_R8)
	var row := map_width + 1
	for z in map_height + 1:
		for x in map_width + 1:
			var encoded := clampf((heights[z * row + x] + HEIGHT_OFFSET) / HEIGHT_RANGE, 0.0, 1.0)
			image.set_pixel(x, z, Color(encoded, encoded, encoded, 1.0))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
