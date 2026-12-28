shader_type canvas_item;

// Cheap analog FPV feed look: scanlines, rolling static, and a soft vignette.
// Intentionally avoids SCREEN_TEXTURE so it stays fast on mobile WebGL2.

uniform float static_amount : hint_range(0.0, 0.3) = 0.055;
uniform float scanline_amount : hint_range(0.0, 0.3) = 0.08;
uniform float vignette_amount : hint_range(0.0, 1.0) = 0.42;
uniform float speed = 1.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

void fragment() {
	vec2 uv = UV;
	float roll = floor(TIME * 24.0 * speed);
	float n = hash(uv * vec2(320.0, 180.0) + roll);
	float scan = sin(uv.y * 720.0) * 0.5 + 0.5;
	vec2 centered = uv - 0.5;
	float vignette = smoothstep(0.78, 0.22, length(centered * vec2(1.15, 1.0)));

	float alpha = n * static_amount + (1.0 - scan) * scanline_amount;
	alpha += (1.0 - vignette) * vignette_amount;
	COLOR = vec4(vec3(0.85, 0.95, 0.90) * n, clamp(alpha, 0.0, 0.65));
}
