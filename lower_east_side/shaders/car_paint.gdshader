shader_type spatial;
// The painted body of a car (scripts/cars.gd): its colour, dulled by street dirt that is thickest
// along the sills and wheel arches. A patrol car is black, with white doors and roof.

uniform vec3 color : source_color = vec3(0.3, 0.05, 0.05);
uniform float dirt : hint_range(0.0, 1.0) = 0.6;
uniform bool patrol = false;
uniform bool striped = false;  // two stripes from the hood over the roof (car_target.gd, custom_paint)
uniform vec3 stripe : source_color = vec3(0.9);

varying vec3 at;
varying float up;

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
	at = VERTEX;
	up = NORMAL.y;
}

void fragment() {
	vec3 c = color;
	if (patrol) {
		bool white = at.y > 1.0 || (abs(at.z + 0.02) < 0.98 && at.y > 0.3);
		c = white ? vec3(0.62, 0.62, 0.6) : vec3(0.012, 0.012, 0.016);
	}
	if (striped && up > 0.3 && abs(abs(at.x) - 0.24) < 0.1) {
		c = stripe;
	}
	float n = noise(at.zy * vec2(2.3, 5.0)) * 0.6 + noise(at.zx * 7.0) * 0.4;
	float grime = clamp(smoothstep(0.85, 0.2, at.y) * 0.75 + (n - 0.45) * 0.5, 0.0, 1.0) * dirt;
	ALBEDO = mix(c, vec3(0.105, 0.095, 0.08), grime);
	ROUGHNESS = mix(0.32, 0.85, grime);
	METALLIC = 0.1;
	SPECULAR = 0.6;
}
