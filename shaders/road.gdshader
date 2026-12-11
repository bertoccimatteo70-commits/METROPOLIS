shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 asphalt_base : source_color = vec3(0.115, 0.120, 0.128);
uniform vec3 asphalt_light : source_color = vec3(0.205, 0.208, 0.215);
uniform vec3 asphalt_dark : source_color = vec3(0.075, 0.080, 0.088);
uniform float wear_strength : hint_range(0.0, 1.0) = 0.32;

varying vec3 world_pos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
	return value_noise(p) * 0.62 + value_noise(p * 2.03 + 17.0) * 0.38;
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float broad = fbm2(p * 0.32 + 5.0);
	float fine = value_noise(p * 7.5);
	float grain = value_noise(p * 22.0);
	float patches = smoothstep(0.55, 0.82, fbm2(p * 0.10 + 41.0));

	vec3 col = mix(asphalt_base, asphalt_light, broad * 0.32);
	col = mix(col, asphalt_dark, patches * 0.28);

	// Wheel tracks run along the road. UV.x goes from the left edge to the
	// right edge, so the two darker bands sit where vehicles pass.
	float left_wear = exp(-pow((UV.x - 0.30) / 0.075, 2.0));
	float right_wear = exp(-pow((UV.x - 0.70) / 0.075, 2.0));
	float track = (left_wear + right_wear) * wear_strength;
	col = mix(col, asphalt_dark * 1.14, track * 0.30);

	// Aggregate grain and small patched repairs.
	col *= 0.93 + grain * 0.14 + fine * 0.05;
	col = mix(col, asphalt_light * 1.06, patches * 0.10);

	ALBEDO = col;
	ROUGHNESS = 0.90 - fine * 0.05;
	SPECULAR = 0.30;
}
