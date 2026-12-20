// Echoes of the Impossible — architecture material.
// Illustration-style stone: baked AO (COLOR.a), soft bevel highlights, recessed tile
// inlays on walkable tops, paper grain, wrapped lambert with real shadows, height fog
// that dissolves structures into the void, and a "materialize" dissolve for memory
// architecture.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_disabled;

uniform vec4 tint : source_color = vec4(1.0);
uniform float use_vertex_color = 1.0;
uniform float use_uv_details = 1.0;
#include "res://shaders/sky_common.gdshaderinc"
uniform float bg_mix = 0.0;
uniform float fog_top = -1.0;
uniform float fog_bottom = -8.0;
uniform vec3 glow_color : source_color = vec3(0.95, 0.77, 0.42);
uniform float glow_strength = 1.8;
uniform float edge_strength = 0.09;
uniform float inset_strength = 0.16;
uniform float grain = 0.03;
uniform float dissolve = 1.0;
uniform vec3 dissolve_color : source_color = vec3(1.0, 0.86, 0.55);
uniform float wrap_light = 0.18;
uniform float pulse = 0.0;

varying vec3 wpos;

float hash3(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base = mix(vec3(1.0), COLOR.rgb, use_vertex_color) * tint.rgb;
	float ao = mix(1.0, COLOR.a, use_vertex_color);
	int code = int(UV2.x + 0.5);
	float walkable = float(code & 1);
	int mask = code >> 1;
	vec2 e2 = min(UV, vec2(1.0) - UV);
	float d = min(e2.x, e2.y);
	float du0 = ((mask & 1) != 0) ? 1.0 : UV.x;
	float du1 = ((mask & 2) != 0) ? 1.0 : 1.0 - UV.x;
	float dv0 = ((mask & 4) != 0) ? 1.0 : UV.y;
	float dv1 = ((mask & 8) != 0) ? 1.0 : 1.0 - UV.y;
	float de = min(min(du0, du1), min(dv0, dv1));
	float edge = (1.0 - smoothstep(0.0, 0.045, de)) * use_uv_details;
	float inlay = walkable * use_uv_details * (smoothstep(0.075, 0.09, d) - smoothstep(0.105, 0.12, d));
	float g = (hash3(floor(wpos * 28.0)) - 0.5) * grain;
	float emis = UV2.y;

	vec3 col = base * ao;
	col += base * edge * edge_strength * 3.0 * (1.0 - emis);
	col *= 1.0 - inlay * inset_strength;
	col += vec3(g);

	vec3 extra = vec3(0.0);
	if (dissolve < 0.999) {
		float n = hash3(floor(wpos * 7.0) + vec3(0.5));
		float t = dissolve * 1.15 - 0.075;
		if (n > t) {
			discard;
		}
		extra += dissolve_color * smoothstep(t - 0.12, t, n) * 2.0;
	}

	float f = clamp((fog_top - wpos.y) / max(fog_top - fog_bottom, 0.001), 0.0, 1.0);
	f = f * f * (3.0 - 2.0 * f);
	f = max(f, bg_mix);
	vec3 fog_color = sky_gradient(SCREEN_UV);
	ALBEDO = col * (1.0 - f);
	EMISSION = (glow_color * emis * (glow_strength + pulse) + extra) * (1.0 - f) + fog_color * f;
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrapped = clamp((ndl + wrap_light) / (1.0 + wrap_light), 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * wrapped / PI;
}
