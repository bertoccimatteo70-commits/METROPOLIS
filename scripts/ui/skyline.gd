extends Control
## Procedural night skyline drawn once behind the main menu.

const LAYERS := [
	{"color": Color(0.086, 0.125, 0.157, 0.55), "min_h": 0.18, "max_h": 0.5, "min_w": 26.0, "max_w": 64.0},
	{"color": Color(0.062, 0.094, 0.125, 0.8), "min_h": 0.1, "max_h": 0.36, "min_w": 34.0, "max_w": 82.0},
	{"color": Color(0.031, 0.055, 0.075, 1.0), "min_h": 0.05, "max_h": 0.24, "min_w": 40.0, "max_w": 100.0},
]


func _ready() -> void:
	resized.connect(queue_redraw)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 10.0 or h < 10.0:
		return

	var horizon := h * 0.16
	draw_line(Vector2(0.0, horizon), Vector2(w, horizon), Color(0.263, 0.851, 0.69, 0.08), 1.0)

	for layer_index in LAYERS.size():
		var layer: Dictionary = LAYERS[layer_index]
		var rng := RandomNumberGenerator.new()
		rng.seed = 7717 + layer_index * 131
		var x := -rng.randf_range(0.0, 60.0)
		while x < w + 40.0:
			var building_w := rng.randf_range(layer["min_w"], layer["max_w"])
			var building_h := h * rng.randf_range(layer["min_h"], layer["max_h"])
			var top := h - building_h
			var color: Color = layer["color"]
			draw_rect(Rect2(x, top, building_w, building_h), color)

			if rng.randf() < 0.35:
				draw_rect(Rect2(x, top - 6.0, building_w * 0.55, 6.0), color)
			if rng.randf() < 0.18:
				draw_line(Vector2(x + building_w * 0.5, top), Vector2(x + building_w * 0.5, top - rng.randf_range(10.0, 34.0)), color, 2.0)

			if layer_index == 2:
				_draw_windows(rng, x, top, building_w, building_h)

			x += building_w + rng.randf_range(4.0, 18.0)


func _draw_windows(rng: RandomNumberGenerator, x: float, top: float, building_w: float, building_h: float) -> void:
	var columns := int((building_w - 12.0) / 9.0)
	var rows := int((building_h - 16.0) / 12.0)
	for column in columns:
		for row in rows:
			if rng.randf() < 0.16:
				var window_color := Color(0.949, 0.702, 0.361, rng.randf_range(0.25, 0.6))
				draw_rect(Rect2(x + 8.0 + column * 9.0, top + 10.0 + row * 12.0, 3.0, 4.5), window_color)
