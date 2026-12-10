shader_type canvas_item;

uniform vec3 top_color : source_color = vec3(0.043, 0.055, 0.078);
uniform vec3 bottom_color : source_color = vec3(0.016, 0.027, 0.039);
uniform vec3 accent_color : source_color = vec3(0.263, 0.851, 0.690);
uniform vec3 warm_color : source_color = vec3(0.949, 0.702, 0.361);
uniform float grid_strength : hint_range(0.0, 0.2) = 0.03;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void fragment() {
	vec2 uv = UV;
	vec3 col = mix(top_color, bottom_color, smoothstep(0.0, 1.0, uv.y * (0.55 + uv.y * 0.65)));

	// Warm city glow from the lower right.
	float warm = exp(-length((uv - vec2(0.86, 1.04)) * vec2(1.0, 1.35)) * 3.0);
	col += warm_color * warm * 0.16;

	// Cool accent glow from the lower left.
	float cool = exp(-length((uv - vec2(0.12, 1.02)) * vec2(1.0, 1.5)) * 3.4);
	col += accent_color * cool * 0.07;

	// Faint isometric grid.
	vec2 p = uv * vec2(24.0, 14.0);
	float l1 = abs(sin((p.x + p.y) * 1.5708));
	float l2 = abs(sin((p.x - p.y) * 1.5708));
	float lines = max(smoothstep(0.965, 1.0, l1), smoothstep(0.965, 1.0, l2));
	col += accent_color * lines * grid_strength;

	// Vignette and fine grain.
	vec2 v = uv - 0.5;
	col *= 1.0 - dot(v, v) * 0.6;
	float grain = hash(uv * 640.0 + floor(TIME * 8.0));
	col += (grain - 0.5) * 0.012;

	COLOR = vec4(col, 1.0);
}
