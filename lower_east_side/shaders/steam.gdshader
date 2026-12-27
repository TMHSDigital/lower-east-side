shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
// Steam rising from a manhole: a card that turns to the camera, with noise drifting up it. It does
// not ask how far off what is behind it is (hint_depth_texture): one shader that does has the depth
// of the whole picture copied for it every frame, which cost as much as all the street furniture.

uniform float glow_on = 0.0;
varying float far;
varying flat float own;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 to = CAMERA_POSITION_WORLD - at;
	far = length(to);
	vec3 side = normalize(vec3(to.z, 0.0, -to.x) + vec3(0.0001, 0.0, 0.0));
	own = fract(at.x * 0.37 + at.z * 0.73);
	// It leans with the wind the higher it gets.
	vec3 p = at + side * VERTEX.x * (0.45 + UV.y * 1.1) + vec3(0.0, VERTEX.y, 0.0) + vec3(0.8, 0.0, 0.35) * UV.y * UV.y;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(p, 1.0)).xyz;
	// Most of the city's manholes are too far to be seen, or too near: nothing is drawn there at all.
	if (far > 85.0 || far < 4.5) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	float x = abs(UV.x - 0.5) * 2.0;
	float body = (1.0 - smoothstep(0.25, 1.0, x)) * smoothstep(0.0, 0.06, UV.y) * (1.0 - smoothstep(0.25, 1.0, UV.y));
	vec2 q = vec2(UV.x * 2.2 + own * 17.0, UV.y * 1.9 - TIME * 0.42);
	float n = vnoise(q + vnoise(q * 1.7 + TIME * 0.1)) * 0.6 + vnoise(q * 2.7 + 9.0) * 0.4;
	float a = body * smoothstep(0.22, 0.75, n + 0.12) * 0.72;
	// Thinner from 12 m in and gone by the time one is near: from the camera behind a car it would
	// hide half the street.
	a *= smoothstep(4.5, 12.0, far) * (1.0 - smoothstep(60.0, 85.0, far));
	ALBEDO = mix(vec3(0.62, 0.63, 0.64), vec3(0.30, 0.20, 0.115), glow_on);
	ALPHA = a;
}
