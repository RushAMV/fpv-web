shader_type spatial;
render_mode cull_disabled;

// Leaves, bushes and grass cards. COLOR.r = wind amount, COLOR.g = shade, COLOR.b = hue.

uniform sampler2D tex : source_color, repeat_disable, filter_linear_mipmap;
uniform vec3 tint : source_color = vec3(1.0);
uniform float wind = 0.12;
uniform float cutoff = 0.35;
global uniform float thermal;
uniform float heat = 0.66;

varying vec3 soft_normal;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * 1.7 + w.x * 0.35 + w.z * 0.27) + 0.5 * sin(TIME * 4.3 + w.x * 1.9 + w.y * 1.3);
	VERTEX += vec3(sway, 0.15 * sway, 0.6 * sway) * wind * COLOR.r;
	soft_normal = (MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	vec4 c = texture(tex, UV);
	if (c.a < cutoff) {
		discard;
	}
	c.rgb = mix(vec3(dot(c.rgb, vec3(0.3, 0.6, 0.1))), c.rgb, 0.78);
	ALBEDO = c.rgb * tint * mix(vec3(0.80, 0.86, 0.74), vec3(0.98, 0.90, 0.62), COLOR.b) * mix(0.28, 0.86, COLOR.g);
	// Keep the rounded crown normal on both sides, so trees shade as one volume.
	NORMAL = normalize(soft_normal);
	BACKLIGHT = vec3(0.07, 0.09, 0.03) * COLOR.g;
	ROUGHNESS = 0.85;
	SPECULAR = 0.15;
	if (thermal > 0.5) {
		float h = heat * mix(0.62, 1.06, COLOR.g) * mix(0.80, 1.15, clamp(dot(c.rgb, vec3(1.1)), 0.0, 1.0));
		ALBEDO = vec3(0.0);
		BACKLIGHT = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = vec3(pow(h, 2.2));
	}
}
