shader_type spatial;
// The East River: opaque, one flat sheet. Two layers of drifting noise bend the light near by;
// further off the ripples are smaller than a pixel, so they fade into a rougher, even surface.

// Both set by weather.gd, as on the streets.
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
uniform float raining : hint_range(0.0, 1.0) = 0.0;

varying vec3 wpos;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Smooth noise: its slope (xy) and its value (z).
vec3 slope(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	vec2 du = 6.0 * f * (1.0 - f);
	float a = hash(i);
	float b = hash(i + vec2(1.0, 0.0));
	float c = hash(i + vec2(0.0, 1.0));
	float d = hash(i + vec2(1.0, 1.0));
	float k = a - b - c + d;
	return vec3(du * (vec2(b - a, c - a) + k * u.yx), a + (b - a) * u.x + (c - a) * u.y + k * u.x * u.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = wpos.xz;
	float far = length(VERTEX);
	float ripple = 1.0 - smoothstep(40.0, 260.0, far);
	vec3 swell = slope(p * vec2(0.09, 0.14) + TIME * vec2(0.10, 0.16));
	vec2 g = swell.xy * 0.10;
	if (ripple > 0.01) {
		g += slope(p * 0.75 + TIME * vec2(-0.5, 0.35)).xy * 0.10 * ripple;
		g += slope(p * 2.9 + TIME * vec2(0.9, 0.7)).xy * (0.05 + 0.10 * raining) * ripple;
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(-g.x, 1.0, -g.y)), 0.0)).xyz);
	ALBEDO = mix(vec3(0.030, 0.050, 0.050), vec3(0.045, 0.068, 0.062), swell.z) * mix(1.0, 0.8, wetness);
	ROUGHNESS = mix(mix(0.30, 0.12, ripple), 0.38, raining * 0.7);
	SPECULAR = 0.5;
}
