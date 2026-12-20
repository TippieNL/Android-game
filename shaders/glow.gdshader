// Additive camera-facing glow sprite (collectible halos, motes, tap ripples).
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(1.0, 0.85, 0.5, 1.0);
uniform float intensity = 1.0;
uniform float falloff = 2.2;
uniform float ring = 0.0;
uniform float ring_radius = 0.7;
uniform bool billboard = true;

void vertex() {
	if (billboard) {
		mat4 bb = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		bb = bb * mat4(
			vec4(length(MODEL_MATRIX[0].xyz), 0.0, 0.0, 0.0),
			vec4(0.0, length(MODEL_MATRIX[1].xyz), 0.0, 0.0),
			vec4(0.0, 0.0, length(MODEL_MATRIX[2].xyz), 0.0),
			vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	}
}

void fragment() {
	float d = length(UV - vec2(0.5)) * 2.0;
	float core = pow(max(1.0 - d, 0.0), falloff);
	float r = ring * smoothstep(0.08, 0.0, abs(d - ring_radius));
	float a = (core + r) * color.a * intensity;
	ALBEDO = color.rgb * a;
}
