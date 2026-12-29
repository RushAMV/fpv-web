shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled, skip_vertex_transform;

// A bullet as a camera sees it: a thin streak as long as it flies during one exposure,
// white hot at the tip and fading behind, with a small glow around the tip.
// VERTEX.x = across, VERTEX.z = 0 tip .. 1 tail, UV2.x = 1 for the glow.

varying float glow;
varying vec3 tint;

void vertex() {
	vec3 tip = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 tail = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 1.0, 1.0)).xyz;
	float size = length(MODEL_MATRIX[0].xyz);
	glow = UV2.x;
	tint = COLOR.rgb;
	if (glow > 0.5) {
		float r = max(size * 4.5, -tip.z * 0.006);
		VERTEX = tip + vec3(VERTEX.x, VERTEX.y, 0.0) * r;
	} else {
		tail.z = min(tail.z, -0.05);
		vec3 at = mix(tip, tail, VERTEX.z);
		vec3 side = cross(normalize(tail - tip + vec3(0.0001)), normalize(at));
		side /= max(length(side), 0.001);
		// Never thinner than about a pixel and a half, or it would flicker far away.
		VERTEX = at + side * VERTEX.x * max(size, -at.z * 0.0022) * (1.0 - 0.45 * VERTEX.z);
	}
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float light;
	float core;
	if (glow > 0.5) {
		float d = clamp(1.0 - length(p), 0.0, 1.0);
		light = d * d * d * 0.55;
		core = 0.0;
	} else {
		float across = exp(-p.x * p.x * 5.0) * (1.0 - smoothstep(0.75, 1.0, abs(p.x)));
		float along = smoothstep(0.0, 0.04, UV.y) * pow(1.0 - UV.y, 1.7);
		light = across * along;
		core = exp(-p.x * p.x * 22.0) * pow(1.0 - UV.y, 3.0);
	}
	ALBEDO = tint * light * 2.2 + vec3(1.0, 0.92, 0.78) * core * 1.6 * dot(tint, vec3(0.5));
}
