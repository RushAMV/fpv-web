shader_type canvas_item;

// Digital video feed dying: smeared columns, torn bands and dead lines.

uniform float amount = 1.0;  // how much of the picture is lost
uniform float flash = 0.0;  // the blast itself
uniform float beat = 0.0;  // changes with every broken frame

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

float bars(float x, float seed) {
	float v = 0.0;
	float size = 14.0;
	for (int i = 0; i < 4; i++) {
		float c = floor(x * size + seed);
		float f = smoothstep(0.35, 0.65, fract(x * size + seed));
		v += mix(hash(vec2(c, seed)), hash(vec2(c + 1.0, seed)), f) * 0.42;
		size *= 2.3;
	}
	return v;
}

void fragment() {
	vec2 p = UV;
	float tear = 0.40 + 0.32 * hash(vec2(beat, 3.0));  // columns above, dashes below
	float slot = floor(p.y * 9.0 + hash(vec2(beat, 8.0)));
	float slip = (hash(vec2(slot, beat)) - 0.5) * 0.05 * step(0.62, hash(vec2(slot, beat + 5.0)));
	float col = bars(p.x + slip, floor(beat * 0.34) + step(tear, p.y) * 7.0);
	col = pow(clamp(col * 0.80, 0.0, 1.0), 4.6) * 1.25 + 0.05;
	float row = floor(p.y * 110.0);
	float cell = floor(p.x * mix(10.0, 46.0, hash(vec2(row, beat))));
	float dash = pow(hash(vec2(cell, row + beat * 13.0)), 5.0) * 0.95;
	float low = step(tear, p.y) * step(p.y, tear + 0.22 + 0.4 * hash(vec2(beat, 1.0)));
	float v = mix(col, dash * 0.8 + 0.04, low);
	v *= 1.0 - 0.95 * step(abs(p.y - tear + 0.03), 0.006) - 0.9 * step(abs(p.y - 0.245), 0.004);
	v *= 0.88 + 0.12 * sin(p.y * 900.0);
	// The picture returns in bands.
	float band = hash(vec2(floor(p.y * 17.0), beat));
	float cover = step(1.0 - amount * 1.02, band);
	vec3 rgb = vec3(v, v * 1.01, v * 1.02);
	float r = length((p - vec2(0.5, 0.55)) * vec2(1.6, 1.0));
	vec3 fire = mix(vec3(1.0, 0.97, 0.88), vec3(1.0, 0.58, 0.20), smoothstep(0.05, 0.75, r));
	COLOR = mix(vec4(rgb, cover), vec4(fire, 1.0), clamp(flash * (1.5 - r * 0.7), 0.0, 1.0));
}
