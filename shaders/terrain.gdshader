shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 grass_a : source_color = vec3(0.196, 0.302, 0.216);
uniform vec3 grass_b : source_color = vec3(0.243, 0.361, 0.251);
uniform vec3 shore_color : source_color = vec3(0.596, 0.549, 0.396);
uniform vec3 line_color : source_color = vec3(0.055, 0.086, 0.078);
uniform float line_opacity : hint_range(0.0, 1.0) = 0.32;
uniform float major_opacity : hint_range(0.0, 1.0) = 0.5;
uniform float cell_size = 1.0;
uniform float grid_extent = 32.0;
uniform float major_every = 8.0;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float line_mask(vec2 coord) {
	vec2 deriv = max(fwidth(coord), vec2(0.0001));
	vec2 dist = abs(fract(coord + 0.5) - 0.5) / deriv;
	return 1.0 - smoothstep(0.0, 1.4, min(dist.x, dist.y));
}

void fragment() {
	vec2 p = world_pos.xz / cell_size;
	float noise = fract(sin(dot(floor(p), vec2(12.9898, 78.233)) + 4.1414) * 43758.5453);
	float checker = mod(floor(p.x) + floor(p.y), 2.0);

	vec3 base = mix(grass_a, grass_b, noise);
	base *= 1.0 - checker * 0.03;

	float minor = line_mask(p) * line_opacity;
	float major = line_mask(p / major_every) * major_opacity;
	base = mix(base, line_color, max(minor, major));

	float edge = max(abs(world_pos.x), abs(world_pos.z));
	float shore = smoothstep(grid_extent - 1.0, grid_extent - 0.15, edge);
	base = mix(base, shore_color, shore);

	ALBEDO = base;
	ROUGHNESS = 0.94;
	SPECULAR = 0.15;
}
