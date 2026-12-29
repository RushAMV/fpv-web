shader_type spatial;

// Plain painted things: people, small vehicle parts, the crashed drone.
// COLOR.rgb is the paint. In the thermal picture they show their heat instead.

global uniform float thermal;
uniform bool srgb = false;
uniform bool heat_in_alpha = false;  // each part has its own temperature
uniform float heat = 0.6;
uniform float roughness = 0.9;
uniform float metal = 0.0;

void fragment() {
	ALBEDO = srgb ? pow(COLOR.rgb, vec3(2.2)) : COLOR.rgb;
	ROUGHNESS = roughness;
	METALLIC = metal;
	SPECULAR = 0.3;
	if (thermal > 0.5) {
		float h = (heat_in_alpha ? COLOR.a : heat) * mix(0.72, 1.0, smoothstep(0.0, 0.75, dot(NORMAL, VIEW)));
		ALBEDO = vec3(0.0);
		METALLIC = 0.0;
		SPECULAR = 0.0;
		EMISSION = vec3(pow(h, 2.2));
	}
}
