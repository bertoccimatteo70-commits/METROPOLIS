shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 concrete : source_color = vec3(0.72, 0.72, 0.69);

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 tint = COLOR.rgb;
	vec2 grid = abs(fract(world_pos.xz * 0.72) - 0.5);
	float joints = 1.0 - smoothstep(0.0, 0.035, min(grid.x, grid.y));
	// Joints belong on paving, not on the green planter island.
	float paving = step(abs(tint.g - tint.r), 0.075);
	float grain = value_noise(world_pos.xz * 11.0);
	vec3 col = concrete * tint;
	col *= 0.93 + grain * 0.09;
	col = mix(col, col * 0.72, joints * 0.40 * paving);
	ALBEDO = col;
	ROUGHNESS = mix(0.94, 0.86, joints * paving);
	SPECULAR = 0.22;
}
