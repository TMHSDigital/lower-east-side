shader_type spatial;
render_mode depth_draw_never, shadows_disabled;
// The wet street round an open hydrant (world/spray.gd): dark and glossy, with rings where the
// water comes down and a stream along the gutter. UV 0..1 over the patch, y from the curb out.

uniform float strength = 1.0;  // how wet it is by now
uniform vec2 size = vec2(12.0, 9.5);
uniform vec2 lands = vec2(0.5, 0.6);  // where the water comes down, in UV

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float waves(vec2 p) {
	return noise(p * 3.0 + vec2(TIME * 1.1, TIME * 0.6)) + noise(p * 7.0 - vec2(TIME * 1.7, TIME * 0.4)) * 0.5;
}

void fragment() {
	vec2 p = UV * size;
	float rough_edge = noise(p * 0.9) * 0.55 + noise(p * 2.6) * 0.25;
	vec2 d = (UV - lands) * vec2(2.1, 1.75);
	float pool = 1.0 - smoothstep(0.55, 0.8, length(d) + rough_edge * 0.45 - 0.12);
	float gutter = (1.0 - smoothstep(0.35, 0.75, p.y + rough_edge * 0.5)) * smoothstep(0.0, 0.12, UV.x) * smoothstep(1.0, 0.8, UV.x);
	float wet = max(pool, gutter) * strength;
	float e = 0.05;
	float h = waves(p);
	vec2 slope = vec2(waves(p + vec2(e, 0.0)) - h, waves(p + vec2(0.0, e)) - h) / e;
	float near = 1.0 - smoothstep(0.0, 2.6, length((UV - lands) * size));
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(slope.x, 0.0, slope.y, 0.0)).xyz * mix(0.02, 0.1, near));
	float foam = near * smoothstep(0.62, 0.98, noise(p * 9.0 - TIME * 3.0) * 0.6 + noise(p * 24.0 + TIME * 6.0) * 0.5);
	ALBEDO = mix(vec3(0.012, 0.013, 0.014), vec3(0.6, 0.66, 0.7), foam);
	ROUGHNESS = mix(0.06, 0.5, foam);
	SPECULAR = 0.28;
	ALPHA = wet * mix(0.72, 0.85, foam);
}
