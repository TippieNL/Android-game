// NERA's cloak: vertical gradient in object space, soft rim light so she always reads
// against the architecture, and a gentle emissive pulse along the hem.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_disabled;

uniform vec3 top_color : source_color = vec3(0.56, 0.23, 0.15);
uniform vec3 bottom_color : source_color = vec3(0.93, 0.54, 0.42);
uniform float y_low = 0.0;
uniform float y_high = 0.8;
uniform vec3 rim_color : source_color = vec3(1.0, 0.85, 0.6);
uniform float rim_strength = 0.55;
uniform vec3 hem_color : source_color = vec3(0.95, 0.77, 0.42);
uniform float hem_strength = 0.0;
uniform float hem_height = 0.06;
uniform float fade = 1.0;
uniform float flash = 0.0;

varying float ly;

void vertex() {
	ly = VERTEX.y;
}

void fragment() {
	float t = clamp((ly - y_low) / max(y_high - y_low, 0.001), 0.0, 1.0);
	vec3 col = mix(bottom_color, top_color, t);
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	float hem = (1.0 - smoothstep(y_low, y_low + hem_height, ly)) * hem_strength;
	ALBEDO = col;
	EMISSION = rim_color * rim * rim_strength + hem_color * hem * (0.7 + 0.3 * sin(TIME * 2.4)) + vec3(flash);
	if (fade < 0.999) {
		float n = fract(sin(dot(floor(FRAGCOORD.xy / 2.0), vec2(12.9898, 78.233))) * 43758.5453);
		if (n > fade) {
			discard;
		}
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	float wrapped = clamp((ndl + 0.35) / 1.35, 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * wrapped / PI;
}
