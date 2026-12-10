shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec3 shallow_color : source_color = vec3(0.098, 0.318, 0.345);
uniform vec3 deep_color : source_color = vec3(0.031, 0.125, 0.176);
uniform float wave_height = 0.035;
uniform float wave_speed = 0.7;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float w = sin(world_pos.x * 0.32 + TIME * wave_speed) + cos(world_pos.z * 0.27 - TIME * wave_speed * 0.8);
	VERTEX.y += w * wave_height;
}

void fragment() {
	float ripple = sin(world_pos.x * 0.55 + TIME * wave_speed * 1.6) * cos(world_pos.z * 0.5 - TIME * wave_speed * 1.1);
	vec3 col = mix(deep_color, shallow_color, ripple * 0.14 + 0.5);
	ALBEDO = col;
	ROUGHNESS = 0.16;
	METALLIC = 0.0;
	SPECULAR = 0.65;
}
