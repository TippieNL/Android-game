// Screen-filling backdrop drawn on a quad parented to the camera.
// Three-stop vertical gradient, slow drifting haze, a soft horizon glow and sparse
// twinkling motes. Cheap: a handful of ALU ops per pixel, no textures.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

#include "res://shaders/sky_common.gdshaderinc"
uniform vec3 glow_color : source_color = vec3(0.95, 0.77, 0.42);
uniform float stars = 0.6;
uniform float haze = 0.5;
uniform float glow = 0.25;
uniform float time_scale = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	float t = TIME * time_scale;
	float y = uv.y;
	vec3 col = sky_gradient(uv);
	// drifting haze bands
	float h = noise(vec2(uv.x * 2.2 + t * 0.008, uv.y * 5.0)) * 0.6 + noise(vec2(uv.x * 5.0 - t * 0.012, uv.y * 11.0)) * 0.4;
	col += (h - 0.5) * 0.06 * haze * (0.4 + y);
	// horizon glow
	float hg = exp(-pow((y - 0.88) * 4.0, 2.0)) * glow;
	col += glow_color * hg * (0.75 + 0.25 * sin(t * 0.2));
	// motes / distant stars
	vec2 g = uv * vec2(90.0, 50.0);
	vec2 cell = floor(g);
	float r = hash(cell);
	vec2 p = fract(g) - vec2(hash(cell + 3.1), hash(cell + 7.7));
	float s = step(0.965, r) * smoothstep(0.06, 0.0, length(p)) * (0.55 + 0.45 * sin(t * (0.6 + r * 2.0) + r * 40.0));
	col += vec3(s) * stars * (1.0 - y * 0.6);
	ALBEDO = col;
}
