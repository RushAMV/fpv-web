shader_type spatial;

// Ground: COLOR.r = old concrete, COLOR.g = dirt, the rest is grass. Wet near water.

uniform sampler2D grass_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D dirt_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D concrete_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D concrete_n : repeat_enable, filter_linear_mipmap;
uniform sampler2D dirt_n : repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
global uniform float thermal;
uniform float water_level = -0.07;
uniform float brightness = 1.0;
uniform float bounce = 1.0;  // bounced sunlight, nearly none at night
uniform bool vol_on = false;
uniform sampler3D light_vol : hint_default_white, repeat_disable, filter_linear;
uniform vec3 vol_origin;
uniform vec3 vol_size = vec3(1.0);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = world_pos.xz;
	float cloud = texture(noise_tex, p * 0.013).r;
	float fine = texture(noise_tex, p * 0.17).g;
	float edge = (fine - 0.5) * 0.9 + (cloud - 0.5) * 0.5;
	float concrete = smoothstep(0.42, 0.58, COLOR.r + edge * 0.6 * step(0.02, COLOR.r));
	float dirt = smoothstep(0.35, 0.65, COLOR.g + edge * step(0.02, COLOR.g));

	vec3 grass = texture(grass_tex, p / 3.1).rgb * mix(vec3(0.60, 0.62, 0.52), vec3(1.05, 0.92, 0.70), cloud);
	vec3 soil = texture(dirt_tex, p / 3.7).rgb;
	vec3 slab = texture(concrete_tex, p / 5.0).rgb * 0.9;
	// Joints between the cast slabs, with weeds growing in them.
	vec2 joint = abs(fract(p / 4.0 + 0.5) - 0.5) * 4.0;
	float gap = 1.0 - smoothstep(0.02, 0.07, min(joint.x, joint.y) + (fine - 0.5) * 0.10);
	slab = mix(slab, vec3(0.075, 0.095, 0.03), gap);

	vec3 col = mix(mix(grass, soil, dirt), slab, concrete);
	vec3 nm = mix(texture(dirt_n, p / 3.7).xyz, texture(concrete_n, p / 5.0).xyz, concrete) * 2.0 - 1.0;
	// Bare rock where the ground is steep.
	vec3 up = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float rock = smoothstep(0.84, 0.70, up.y + edge * 0.12);
	vec2 side = abs(up.x) > abs(up.z) ? world_pos.zy : world_pos.xy;
	vec3 stone = texture(concrete_tex, side / vec2(9.0, 6.0)).rgb * vec3(0.62, 0.56, 0.48);
	stone *= 0.65 + 0.7 * texture(noise_tex, vec2(side.x * 0.012, side.y * 0.11)).r;
	col = mix(col, stone, rock);

	float wet = smoothstep(0.16, -0.02, world_pos.y - water_level + (cloud - 0.5) * 0.08);
	col *= mix(1.0, 0.45, wet);
	ALBEDO = col * brightness * mix(0.4, 1.0, COLOR.a);
	if (vol_on) {
		vec3 at = (world_pos + vec3(0.0, 0.9, 0.0) - vol_origin).xzy / vol_size.xzy;
		vec2 l = texture(light_vol, at).rg;
		float inside = step(0.0, min(at.x, at.y)) * step(max(at.x, at.y), 1.0);
		col *= mix(vec3(1.0), vec3(1.02, 0.94, 0.86), 1.0 - concrete);
		ALBEDO = col * brightness;
		AO = mix(1.0, 0.10 + 0.90 * pow(l.r, 0.72), inside);
		EMISSION = col * vec3(1.0, 0.93, 0.82) * (l.g * 0.85 + 0.022) * bounce * inside;
	}
	ROUGHNESS = mix(0.95, 0.35, wet);
	SPECULAR = mix(0.2, 0.5, wet);
	nm = normalize(vec3(nm.xy * mix(1.0, 0.3, wet), max(nm.z, 0.3)));
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	NORMAL = normalize((VIEW_MATRIX * vec4(n + vec3(nm.x, 0.0, -nm.y), 0.0)).xyz);
	if (thermal > 0.5) {
		// Grass cools quickly, bare soil less, old concrete stays warm, wet ground is cold.
		float blades = dot(texture(grass_tex, p / 3.1).rgb, vec3(0.333)) * 1.3;
		float h = 0.21 + 0.30 * (cloud - 0.35) + blades * 0.35;
		h = mix(h, 0.44 + 0.25 * (cloud - 0.5) + 0.12 * (fine - 0.5), dirt);
		h = mix(h, 0.63 + 0.20 * (cloud - 0.5) - 0.30 * gap + 0.10 * (fine - 0.5), concrete);
		h = mix(h, 0.50 + 0.3 * (cloud - 0.5), rock);
		h = mix(h, 0.10, smoothstep(0.03, -0.05, world_pos.y - water_level + (cloud - 0.5) * 0.05));
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
		EMISSION = vec3(pow(max(h, 0.02), 2.2));
	}
}
