shader_type canvas_item;

// FPV camera: fisheye lens, motion blur, colour fringing, vignette and grain.
// Motion blur needs no depth buffer (not reliable on mobile WebGL2): each pixel is
// placed on the ground plane or a far shell, then reprojected into the last frame.

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear;
uniform float fisheye = 0.6;
uniform vec2 tan_half = vec2(1.9, 1.09);
uniform mat3 to_prev = mat3(1.0);
uniform vec3 to_prev_offset = vec3(0.0);
uniform vec3 up_view = vec3(0.0, 1.0, 0.0);
uniform float height = 1.0;
uniform float blur = 1.0;
uniform int taps = 12;
uniform float grade = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float diag = length(tan_half);
	float r = max(length(p * tan_half) / diag, 0.0001);
	float corner = atan(diag);
	vec2 src = p * mix(1.0, tan(r * corner) / (diag * r), fisheye);

	vec3 dir = normalize(vec3(src.x * tan_half.x, -src.y * tan_half.y, -1.0));
	float down = -dot(dir, up_view);
	float dist = down > 0.01 ? min(height / down, 28.0) : 28.0;
	vec3 q = to_prev * (dir * dist) + to_prev_offset;
	vec2 streak = vec2(0.0);
	if (q.z < -0.05) {
		vec2 prev = vec2(q.x, -q.y) / (-q.z * tan_half);
		streak = (src - prev) * 0.5 * blur;
		streak *= min(1.0, 0.11 / max(length(streak), 0.0001));
	}

	vec2 uv = src * 0.5 + 0.5;
	vec2 fringe = src * r * r * 0.0035;
	float jitter = hash(FRAGCOORD.xy + fract(TIME) * 61.0);
	vec3 sum = vec3(0.0);
	vec3 weight = vec3(0.0);
	for (int i = 0; i < taps; i++) {
		float f = (float(i) + jitter) / float(taps);
		// Shuffled against f, so a long streak does not split into a rainbow.
		float c = fract(float(i) * 0.618 + jitter) * 2.0 - 1.0;
		vec3 w = vec3(max(c, 0.0) + 0.15, 1.0 - abs(c) + 0.15, max(-c, 0.0) + 0.15);
		sum += textureLod(screen, uv - streak * f + fringe * c, 0.0).rgb * w;
		weight += w;
	}
	vec3 col = sum / weight;
	if (grade > 0.0) {
		// Cheap body camera: little colour, hard contrast, milky burnt highlights.
		float l = dot(col, vec3(0.30, 0.59, 0.11));
		float fire = smoothstep(0.45, 0.75, col.r - col.b) * smoothstep(0.82, 1.0, col.r);
		vec3 g = mix(vec3(l), col, mix(0.62, 1.0, fire)) * vec3(1.015, 1.0, 0.955);
		// Late autumn: lush greens turn to straw.
		float lush = max(g.g - max(g.r, g.b), 0.0);
		g += vec3(0.42, -0.32, 0.02) * lush;
		g = mix(g, g * g * (3.0 - 2.0 * g), 0.45);
		g = mix(g, vec3(1.0, 0.995, 0.98), smoothstep(0.78, 1.05, l) * 0.5 * (1.0 - fire));
		col = mix(col, g, grade);
	}
	col *= 1.0 - 0.75 * smoothstep(0.62, 1.05, r);
	col += (hash(FRAGCOORD.xy * 0.7 + fract(TIME * 1.7) * 37.0) - 0.5) * 0.035;
	COLOR = vec4(col, 1.0);
}
