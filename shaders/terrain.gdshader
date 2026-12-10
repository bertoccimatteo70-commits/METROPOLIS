shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 grass_light : source_color = vec3(0.37, 0.56, 0.29);
uniform vec3 grass_dark : source_color = vec3(0.24, 0.38, 0.20);
uniform vec3 dry_grass : source_color = vec3(0.55, 0.51, 0.32);
uniform vec3 sand : source_color = vec3(0.78, 0.70, 0.53);
uniform vec3 seabed : source_color = vec3(0.30, 0.38, 0.28);
uniform vec3 rock : source_color = vec3(0.41, 0.41, 0.36);
uniform vec3 grid_color : source_color = vec3(0.10, 0.17, 0.11);
uniform sampler2D detail_normal : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float water_level = 0.0;
uniform float grid_opacity : hint_range(0.0, 1.0) = 0.14;

varying vec3 world_pos;
varying vec3 world_normal;
varying float v_ao;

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

float line_mask(vec2 coord) {
	// Fixed-width lines: no derivatives, so the Compatibility renderer and web
	// builds never depend on fwidth support.
	vec2 dist = abs(fract(coord + 0.5) - 0.5);
	return 1.0 - smoothstep(0.0, 0.055, min(dist.x, dist.y));
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_ao = COLOR.r;
}

void fragment() {
	float h = world_pos.y - water_level;
	float slope = 1.0 - clamp(world_normal.y, 0.0, 1.0);

	float n_low = fbm2(world_pos.xz * 0.075);
	float n_mid = fbm2(world_pos.xz * 0.31 + 11.0);
	float n_fine = value_noise(world_pos.xz * 1.8 + 4.0);
	float n_micro = value_noise(world_pos.xz * 8.5 + 27.0);

	// Grass has cool and warm patches, plus fine grain.
	vec3 col = mix(grass_dark, grass_light, n_mid * 0.68 + n_fine * 0.22 + n_low * 0.10);
	col *= 0.93 + n_micro * 0.13;

	// Dry patches on open, flat land.
	float dry = smoothstep(0.56, 0.78, n_low) * smoothstep(1.0, 4.5, h);
	col = mix(col, dry_grass, dry * 0.52);

	// Sandy beach with a soft, noisy edge.
	float beach = 1.0 - smoothstep(0.30, 1.35, h + (n_mid - 0.5) * 0.65);
	col = mix(col, sand, beach * 0.96);

	// Pebbles and damp sand close to the water.
	float pebbles = smoothstep(0.80, 0.95, n_micro) * beach;
	col = mix(col, sand * 0.62, pebbles * 0.5);
	float wet = 1.0 - smoothstep(-0.55, 0.22, h);
	col = mix(col, sand * 0.70, wet * 0.58);

	// The seabed stays visible through the shallow water.
	float under = 1.0 - smoothstep(-1.2, 0.0, h);
	col = mix(col, seabed, under);

	// Rock on steep faces. Horizontal strata keep cliffs from looking flat.
	float rock_mask = smoothstep(0.28, 0.60, slope + (n_fine - 0.5) * 0.10);
	float strata = sin(world_pos.y * 3.8 + n_mid * 5.0) * 0.5 + 0.5;
	vec3 cliff = mix(rock * 0.72, rock * 1.08, strata * 0.55 + n_fine * 0.2);
	col = mix(col, cliff, rock_mask);

	// Faint grid on buildable land. It is a city-builder hint, not a texture.
	float land = smoothstep(0.35, 0.9, h);
	float grid = line_mask(world_pos.xz);
	col = mix(col, grid_color, grid * grid_opacity * land * (1.0 - rock_mask * 0.8));

	// Small-scale surface relief from the locally generated normal map.
	NORMAL_MAP = texture(detail_normal, UV).rgb;
	NORMAL_MAP_DEPTH = 0.75;

	// Baked concavity plus slope darkening. This is cheap on web and mobile.
	float ao = mix(0.55, 1.0, v_ao);
	ao *= mix(1.0, 0.78, rock_mask * 0.7);
	AO = clamp(ao, 0.0, 1.0);

	ALBEDO = col;
	ROUGHNESS = 0.93 - wet * 0.20 - beach * 0.04;
	SPECULAR = mix(0.14, 0.30, wet + beach * 0.25);
}
