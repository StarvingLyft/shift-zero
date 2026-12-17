shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_back, blend_mix;

uniform vec4 tint_color : source_color = vec4(0.15, 0.85, 1.0, 1.0);
uniform float pulse_alpha : hint_range(0.0, 1.0) = 0.0;
uniform float fresnel_power : hint_range(0.5, 6.0) = 2.2;
uniform float fill_opacity : hint_range(0.0, 1.0) = 0.22;

void fragment() {
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), fresnel_power);
	float alpha = clamp((fill_opacity + fresnel * 0.78) * pulse_alpha, 0.0, 0.95);
	ALBEDO = tint_color.rgb;
	ALPHA = alpha;
}
