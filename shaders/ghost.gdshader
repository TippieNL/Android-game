// Echo afterimages and not-yet-remembered architecture: translucent, fresnel-lit,
// with slow scanning bands so the player reads it as "not quite real".
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.45, 0.9, 0.85, 1.0);
uniform float alpha = 0.6;
uniform float band_speed = 0.6;
uniform float flicker = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	vec2 e2 = min(UV, vec2(1.0) - UV);
	float edge = 1.0 - smoothstep(0.0, 0.07, min(e2.x, e2.y));
	float band = 0.5 + 0.5 * sin(wpos.y * 9.0 - TIME * band_speed * 6.0);
	float fl = 1.0 - flicker * step(0.5, fract(sin(floor(TIME * 18.0) * 91.3) * 437.5));
	float a = (0.18 + fres * 0.5 + edge * 0.8 + band * 0.12) * alpha * fl;
	ALBEDO = color.rgb * a;
}
