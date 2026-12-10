shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D height_texture : filter_linear, repeat_disable;
uniform vec2 map_size = vec2(64.0, 64.0);
uniform float water_level = 0.0;
uniform float height_offset = 8.0;
uniform float height_range = 32.0;
uniform vec3 shallow_color : source_color = vec3(0.26, 0.56, 0.57);
uniform vec3 deep_color : source_color = vec3(0.04, 0.16, 0.22);
uniform vec3 foam_color : source_color = vec3(0.84, 0.92, 0.89);
uniform float wave_height = 0.03;
uniform float wave_speed = 0.7;

varying vec3 world_pos;


void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(world_pos.x * 0.35 + TIME * wave_speed) + cos(world_pos.z * 0.30 - TIME * wave_speed * 0.8);
	VERTEX.y += w * wave_height;
}


void fragment() {
	vec2 uv = (world_pos.xz + map_size * 0.5) / map_size;
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	float encoded = texture(height_texture, clamp(uv, vec2(0.0), vec2(1.0))).r;
	float bed = encoded * height_range - height_offset;
	float depth = inside > 0.5 ? max(water_level - bed, 0.0) : 7.0;

	vec3 col = mix(shallow_color, deep_color, smoothstep(0.15, 3.2, depth));
	float ripple = sin(world_pos.x * 1.4 + TIME * 1.1) * cos(world_pos.z * 1.2 - TIME * 0.9);
	col *= 0.94 + ripple * 0.06;

	// Foam only where the water is shallow, with a moving edge.
	float foam = (1.0 - smoothstep(0.03, 0.42, depth)) * inside;
	foam *= 0.55 + 0.45 * sin(world_pos.x * 2.3 + TIME * 1.6) * cos(world_pos.z * 2.0 - TIME * 1.3);
	col = mix(col, foam_color, clamp(foam, 0.0, 0.75));

	ALBEDO = col;
	ROUGHNESS = 0.14;
	METALLIC = 0.0;
	SPECULAR = 0.55;
}
