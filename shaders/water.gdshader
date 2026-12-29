shader_type spatial;
render_mode cull_disabled, shadows_disabled;

// Still water with a real mirror image, rendered by a second camera (see factory.gd).

uniform sampler2D mirror_tex : source_color, repeat_disable, filter_linear;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_map : repeat_disable, filter_linear;  // water depth in metres
global uniform float thermal;
uniform vec4 map_rect;  // x, z, width, depth covered by depth_map
uniform bool use_mirror = true;
uniform vec3 sky_color : source_color = vec3(0.62, 0.70, 0.78);
uniform vec3 murk : source_color = vec3(0.075, 0.085, 0.045);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float depth = texture(depth_map, (p - map_rect.xy) / map_rect.zw).r;
	vec2 r1 = texture(noise_tex, p * 0.045 + TIME * vec2(0.006, 0.004)).rg;
	vec2 r2 = texture(noise_tex, p * 0.13 - TIME * vec2(0.009, 0.006)).rg;
	vec2 ripple = (r1 + r2 - 1.0);
	float calm = smoothstep(0.0, 0.5, depth);
	vec3 n = normalize(vec3(ripple.x * 0.10 * calm, 1.0, ripple.y * 0.10 * calm));

	vec3 view = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float fresnel = 0.10 + 0.90 * pow(1.0 - clamp(dot(view, n), 0.0, 1.0), 3.0);
	vec3 mirror = sky_color;
	if (use_mirror) {
		vec2 uv = vec2(1.0 - SCREEN_UV.x, SCREEN_UV.y) + ripple * vec2(0.016, 0.026) * calm;
		mirror = texture(mirror_tex, clamp(uv, 0.002, 0.998)).rgb;
	}
	ALBEDO = murk * (1.0 - fresnel);
	EMISSION = mirror * fresnel * 0.92;
	if (thermal > 0.5) {
		ALBEDO = vec3(0.0);
		EMISSION = vec3(0.005 + 0.006 * r1.x);
	}
	ROUGHNESS = 0.08;
	SPECULAR = thermal > 0.5 ? 0.0 : 0.5;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float body = mix(0.25, 0.96, smoothstep(0.0, 0.55, depth));
	ALPHA = smoothstep(-0.02, 0.05, depth) * max(body, fresnel);
}
