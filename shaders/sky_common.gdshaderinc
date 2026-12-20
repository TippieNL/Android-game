// Shared backdrop gradient so fogged geometry fades into exactly the sky behind it.
uniform vec3 sky_top : source_color = vec3(0.04, 0.07, 0.19);
uniform vec3 sky_mid : source_color = vec3(0.09, 0.16, 0.29);
uniform vec3 sky_bottom : source_color = vec3(0.17, 0.32, 0.39);

vec3 sky_gradient(vec2 uv) {
	float y = uv.y;
	vec3 col = mix(sky_top, sky_mid, smoothstep(0.0, 0.55, y));
	col = mix(col, sky_bottom, smoothstep(0.45, 1.0, y));
	vec2 v = uv - vec2(0.5);
	col *= 1.0 - dot(v, v) * 0.55;
	return col;
}
