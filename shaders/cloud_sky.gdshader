shader_type sky;

// Bright, hazy afternoon sky with soft clouds. Static, so reflections stay cheap.

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 zenith : source_color = vec3(0.36, 0.50, 0.72);
uniform vec3 horizon : source_color = vec3(0.80, 0.83, 0.86);
uniform vec3 ground : source_color = vec3(0.30, 0.31, 0.24);

float cloud_at(vec2 p) {
	float n = texture(noise_tex, p).r * 0.70;
	n += texture(noise_tex, p * 2.7 + 0.37).r * 0.24;
	n += texture(noise_tex, p * 7.3 + 0.11).r * 0.06;
	return n;
}

void sky() {
	float y = EYEDIR.y;
	vec3 col = mix(horizon, zenith, pow(clamp(y, 0.0, 1.0), 0.55));
	if (y > 0.01) {
		vec2 p = EYEDIR.xz / (y + 0.22) * 0.16 + 0.2;
		float d = cloud_at(p);
		float cover = smoothstep(0.42, 0.66, d);
		vec2 to_sun = LIGHT0_DIRECTION.xz * 0.018;
		float lit = clamp(0.75 + (d - cloud_at(p + to_sun)) * 5.0 - smoothstep(0.58, 0.8, d) * 0.35, 0.0, 1.2);
		vec3 cloud = mix(vec3(0.50, 0.53, 0.62), vec3(1.05, 1.02, 0.97), lit);
		col = mix(col, cloud, cover * smoothstep(0.01, 0.16, y));
	}
	float sun = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
	col += vec3(1.0, 0.88, 0.7) * (pow(sun, 900.0) * 6.0 + pow(sun, 24.0) * 0.16);
	COLOR = y < 0.0 ? mix(horizon, ground, smoothstep(0.0, -0.18, y)) : col;
}
