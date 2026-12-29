shader_type spatial;

// Weathered walls. Boxes are textured from world position (no UVs needed); round
// things such as chimneys use their own UVs. COLOR.rgb tints, COLOR.a is baked shade.

uniform sampler2D albedo_tex : source_color, repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
global uniform float thermal;  // 1 = thermal camera
uniform float heat = -1.0;  // brightness there; below 0 it follows from the material
uniform float tile = 4.0;
uniform bool use_uv = false;
uniform bool object_space = false;  // for things that turn, so the paint stays put
uniform vec3 tint : source_color = vec3(1.0);
uniform float grime = 1.0;
uniform float moss = 1.0;
uniform float base_roughness = 0.9;
uniform float metal = 0.0;
uniform float bounce = 1.0;  // bounced sunlight, nearly none at night
uniform bool vol_on = false;
uniform sampler3D light_vol : hint_default_white, repeat_disable, filter_linear;
uniform vec3 vol_origin;
uniform vec3 vol_size = vec3(1.0);

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 tex_pos;
varying vec3 tex_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	tex_pos = object_space ? VERTEX : world_pos;
	tex_normal = object_space ? NORMAL : world_normal;
}

void fragment() {
	vec3 n = normalize(world_normal);
	vec3 a = abs(normalize(tex_normal));
	vec3 t;
	vec3 b;
	vec2 uv;
	if (a.y > a.x && a.y > a.z) {
		uv = tex_pos.xz; t = vec3(1.0, 0.0, 0.0); b = vec3(0.0, 0.0, -1.0);
	} else if (a.x > a.z) {
		uv = vec2(tex_pos.z, -tex_pos.y); t = vec3(0.0, 0.0, 1.0); b = vec3(0.0, 1.0, 0.0);
	} else {
		uv = vec2(tex_pos.x, -tex_pos.y); t = vec3(1.0, 0.0, 0.0); b = vec3(0.0, 1.0, 0.0);
	}
	if (use_uv) {
		uv = UV;
		b = abs(n.y) > 0.95 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
		t = normalize(cross(b, n));
	} else {
		uv /= tile;
		if (object_space) {
			t = normalize(mat3(MODEL_MATRIX) * t);
			b = normalize(mat3(MODEL_MATRIX) * b);
		}
	}

	vec3 col = texture(albedo_tex, uv).rgb;
	// The same picture again, much larger, hides the repeats.
	float broad = dot(texture(albedo_tex, uv.yx * 0.23 + 0.37).rgb, vec3(0.333));
	col *= mix(1.0, broad / dot(textureLod(albedo_tex, uv, 9.0).rgb, vec3(0.333)), 0.45);
	col *= tint * COLOR.rgb;
	vec3 nm = texture(normal_tex, uv).xyz * 2.0 - 1.0;

	// Large stains, rain streaks and moss creeping up from the ground.
	float cloud = texture(noise_tex, (world_pos.xz + world_pos.yy * vec2(0.7, 0.4)) * 0.021).r;
	float along = world_pos.x + world_pos.z;
	float streak = texture(noise_tex, vec2(along * 0.09, world_pos.y * 0.03)).b;
	float wall = 1.0 - a.y;
	col *= mix(1.0, 0.68 + 0.6 * cloud, grime);
	col *= mix(1.0, 1.0 - 0.55 * smoothstep(0.52, 0.75, streak), grime * wall);
	float fine = texture(noise_tex, world_pos.xz * 0.23 + world_pos.y * 0.31).g;
	float low = smoothstep(2.2, 0.0, world_pos.y + (cloud - 0.5) * 4.0);
	float up = smoothstep(0.5, 0.9, n.y) * smoothstep(0.46, 0.62, cloud);
	float green = clamp((low * 0.75 + up) * smoothstep(0.35, 0.65, fine), 0.0, 1.0) * moss;
	col = mix(col, vec3(0.085, 0.115, 0.035), green * 0.8);

	// Cheap ambient occlusion: ceilings and interiors get little sky light.
	float shade = COLOR.a * mix(1.0, 0.45, smoothstep(0.3, 0.9, -n.y));
	ALBEDO = col * mix(0.45, 1.0, shade);
	if (vol_on) {
		// Baked light, read a little in front of the wall.
		vec2 l = texture(light_vol, (world_pos + n * 0.95 - vol_origin).xzy / vol_size.xzy).rg;
		ALBEDO = col;
		AO = 0.10 + 0.90 * pow(l.r, 0.72);
		EMISSION = col * vec3(1.0, 0.93, 0.82) * (l.g * 0.85 + 0.022) * bounce;
	}
	ROUGHNESS = base_roughness;
	METALLIC = metal;
	SPECULAR = 0.35;
	// Bumps turn into sparkle far away, so they fade out.
	nm.xy *= mix(1.0, 0.25, smoothstep(6.0, 45.0, length(VERTEX)));
	NORMAL = normalize((VIEW_MATRIX * vec4(t * nm.x + b * nm.y + n * max(nm.z, 0.2), 0.0)).xyz);
	if (thermal > 0.5) {
		// Masonry keeps the day's warmth, what faces the open sky cools, bare metal is cold.
		float open = vol_on ? texture(light_vol, (world_pos + n * 0.95 - vol_origin).xzy / vol_size.xzy).r : COLOR.a;
		float h = heat;
		if (h < 0.0) {
			h = mix(0.52, 0.33, smoothstep(0.4, 0.9, n.y) * smoothstep(0.3, 0.8, open));
			h = mix(h, 0.13, step(0.05, metal));
			h += (cloud - 0.5) * 0.22 - 0.10 * smoothstep(0.50, 0.75, streak) * wall;
		}
		h *= mix(0.70, 1.0, clamp(dot(texture(albedo_tex, uv).rgb, vec3(0.333)) / dot(textureLod(albedo_tex, uv, 9.0).rgb, vec3(0.333)), 0.0, 1.35));
		h *= mix(0.78, 1.04, clamp(dot(NORMAL, VIEW), 0.0, 1.0));
		ALBEDO = vec3(0.0);
		METALLIC = 0.0;
		SPECULAR = 0.0;
		ROUGHNESS = 1.0;
		EMISSION = vec3(pow(max(h, 0.02), 2.2));
	}
}
