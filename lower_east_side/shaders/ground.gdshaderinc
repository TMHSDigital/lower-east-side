// What the roadway, the sidewalk and the paint share: noise that doesn't sparkle, and the map of
// the curbs (scripts/world/ground.gd).

uniform sampler2D curb_map : filter_linear, repeat_disable;
uniform sampler2D way_map : filter_nearest, repeat_disable;
uniform vec2 map_origin = vec2(0.0);
uniform vec2 map_size = vec2(1.0);
// 0 dry, 1 soaked (set by weather.gd): darker, glossier, with puddles on the asphalt.
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
// 0 dry, 1 pouring (weather.gd): rings spreading on the puddles while it rains.
uniform float raining : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// How much of a pixel `fw` meters wide a line covers whose middle is `x` meters off: a line
// thinner than a pixel gets fainter with distance and never breaks up into dots.
float line_at(float x, float half_w, float fw) {
	return clamp((half_w - abs(x)) / fw + 0.5, 0.0, 1.0) * min(1.0, 2.0 * half_w / fw);
}

// Meters to the curb: more than 0 on the roadway.
float to_curb(vec2 p) {
	return texture(curb_map, (p - map_origin) / map_size).r;
}

// The spot in meters along and across the street it is on or beside.
vec2 by_street(vec2 p) {
	float a = texture(way_map, (p - map_origin) / map_size).r * 3.14159265;
	vec2 t = vec2(cos(a), sin(a));
	return vec2(dot(p, t), dot(p, vec2(-t.y, t.x)));
}
