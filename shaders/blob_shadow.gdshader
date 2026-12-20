// Soft contact shadow under NERA (keeps her grounded even with real shadows off).
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform float strength = 0.38;
uniform vec3 tint : source_color = vec3(0.04, 0.05, 0.12);

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	ALBEDO = tint;
	ALPHA = smoothstep(1.0, 0.15, d) * strength;
}
