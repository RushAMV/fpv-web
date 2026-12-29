shader_type spatial;

// Soldiers, all drawn in one go. Every row of poses holds the joints of one of them.
// CUSTOM0 = two joints, share of the second, body heat. INSTANCE_CUSTOM = row, light, dye.

global uniform float thermal;
uniform sampler2D poses : filter_nearest, repeat_disable;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;

varying vec3 cloth;
varying float light;
varying float warm;
varying float dye;

void vertex() {
	int row = int(INSTANCE_CUSTOM.x + 0.5);
	int a = int(CUSTOM0.x + 0.5) * 3;
	int b = int(CUSTOM0.y + 0.5) * 3;
	float w = CUSTOM0.z;
	vec4 x = mix(texelFetch(poses, ivec2(a, row), 0), texelFetch(poses, ivec2(b, row), 0), w);
	vec4 y = mix(texelFetch(poses, ivec2(a + 1, row), 0), texelFetch(poses, ivec2(b + 1, row), 0), w);
	vec4 z = mix(texelFetch(poses, ivec2(a + 2, row), 0), texelFetch(poses, ivec2(b + 2, row), 0), w);
	cloth = VERTEX;
	vec4 v = vec4(VERTEX, 1.0);
	VERTEX = vec3(dot(x, v), dot(y, v), dot(z, v));
	NORMAL = normalize(vec3(dot(x.xyz, NORMAL), dot(y.xyz, NORMAL), dot(z.xyz, NORMAL)));
	light = INSTANCE_CUSTOM.y;
	dye = INSTANCE_CUSTOM.z;
	warm = CUSTOM0.w;
}

void fragment() {
	float weave = texture(noise_tex, cloth.xy * 5.0 + cloth.z * 2.0).g * 0.6 + texture(noise_tex, cloth.zy * 17.0 + cloth.x * 6.0).r * 0.4;
	vec3 c = pow(COLOR.rgb, vec3(2.2)) * (0.62 + 0.76 * weave) * mix(vec3(1.0), vec3(0.72, 0.76, 0.66), dye);
	ALBEDO = min(c * 1.9 + 0.012, vec3(0.8)) * light;
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
	if (thermal > 0.5) {
		float h = warm * (0.86 + 0.24 * weave) * mix(0.66, 1.0, smoothstep(0.0, 0.8, dot(NORMAL, VIEW)));
		h = warm > 0.45 ? 0.95 + 0.05 * h : h;  // a body outshines everything around it
		ALBEDO = vec3(0.0);
		SPECULAR = 0.0;
		EMISSION = vec3(pow(h, 2.2));
	}
}
