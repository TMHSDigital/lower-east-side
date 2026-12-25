shader_type spatial;
render_mode cull_back, depth_draw_never, shadows_disabled, diffuse_burley;
// The solid water of an open hydrant (world/spray.gd): a tube along the arc. UV.y runs from the
// nozzle to where it lands, UV.x round it. It breaks up into streaks and drops on the way.

uniform float strength = 1.0;
uniform vec3 tint : source_color = vec3(0.80, 0.88, 0.93);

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

void vertex() {
	float wob = noise(vec2(UV.y * 9.0 - TIME * 11.0, abs(UV.x - 0.5) * 8.0)) - 0.5;
	VERTEX += NORMAL * wob * 0.22 * UV.y;
}

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;  // no seam where the tube closes
	float streaks = noise(vec2(x * 13.0, UV.y * 5.0 - TIME * 8.5)) * 0.6 + noise(vec2(x * 31.0, UV.y * 13.0 - TIME * 17.0)) * 0.4;
	float whole = mix(1.0, smoothstep(0.36, 0.72, streaks), smoothstep(0.0, 0.75, UV.y));
	ALBEDO = tint * mix(0.72, 1.0, streaks);
	ROUGHNESS = 0.12;
	SPECULAR = 0.6;
	ALPHA = strength * whole * mix(0.82, 0.42, UV.y) * smoothstep(1.0, 0.9, UV.y) * smoothstep(0.0, 0.45, abs(dot(NORMAL, VIEW)));
}
