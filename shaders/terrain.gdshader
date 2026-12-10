shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 grass_light : source_color = vec3(0.37, 0.56, 0.29);
uniform vec3 grass_dark : source_color = vec3(0.24, 0.38, 0.20);
uniform vec3 dry_grass : source_color = vec3(0.55, 0.51, 0.32);
uniform vec3 sand : source_color = vec3(0.78, 0.70, 0.53);
uniform vec3 seabed : source_color = vec3(0.30, 0.38, 0.28);
uniform vec3 rock : source_color = vec3(0.41, 0.41, 0.36);
uniform vec3 grid_color : source_color = vec3(0.10, 0.17, 0.11);
uniform float water_level = 0.0;
uniform float grid_opacity : hint_range(0.0, 1.0) = 0.22;

varying vec3 world_pos;
varying vec3 world_normal;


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
	return value_noise(p) * 0.65 + value_noise(p * 2.03 + 17.0) * 0.35;
}


float line_mask(vec2 coord) {
	// Fixed-width lines: no derivatives, so the Compatibility renderer and web
	// builds never depend on fwidth support.
	vec2 dist = abs(fract(coord + 0.5) - 0.5);
	return 1.0 - smoothstep(0.0, 0.07, min(dist.x, dist.y));
}


void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}


void fragment() {
	float h = world_pos.y - water_level;
	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);

	float n_low = fbm2(world_pos.xz * 0.09);
	float n_mid = fbm2(world_pos.xz * 0.33 + 11.0);
	float n_fine = value_noise(world_pos.xz * 1.7 + 4.0);

	// Grass has two tones and a little fine grain.
	vec3 col = mix(grass_dark, grass_light, n_mid * 0.7 + n_fine * 0.3);

	// Dry patches on flat land.
	float dry = smoothstep(0.58, 0.78, n_low) * smoothstep(1.2, 4.0, h);
	col = mix(col, dry_grass, dry * 0.55);

	// Sandy beach with a soft, noisy edge.
	float beach = 1.0 - smoothstep(0.35, 1.25, h + (n_mid - 0.5) * 0.55);
	col = mix(col, sand, beach * 0.95);

	// Wet sand and the seabed, kept for shallow edges.
	float wet = 1.0 - smoothstep(-0.55, 0.15, h);
	col = mix(col, sand * 0.72, wet * 0.55);
	float under = 1.0 - smoothstep(-1.1, 0.0, h);
	col = mix(col, seabed, under);

	// Rock on steep faces.
	float rock_mask = smoothstep(0.30, 0.62, slope + (n_fine - 0.5) * 0.10);
	col = mix(col, rock, rock_mask);

	// Faint grid on buildable land.
	float land = smoothstep(0.35, 0.9, h);
	float grid = line_mask(world_pos.xz);
	col = mix(col, grid_color, grid * grid_opacity * land * (1.0 - rock_mask * 0.7));

	ALBEDO = col;
	ROUGHNESS = 0.93;
	SPECULAR = 0.16;
}
