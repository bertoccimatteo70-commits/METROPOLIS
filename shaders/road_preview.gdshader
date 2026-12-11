shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, depth_test_disabled;

uniform vec4 tint : source_color = vec4(0.30, 0.95, 0.62, 0.46);

void fragment() {
	ALBEDO = tint.rgb;
	ALPHA = tint.a;
}
