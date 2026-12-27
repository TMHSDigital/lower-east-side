// The light of the street lamps and the signs on whatever stands near the ground: a map of the
// city with every lamp and sign drawn into it (scripts/world/street_glow.gd), so that thousands
// of them light the street for the price of one look.

uniform sampler2D glow_map : filter_linear, repeat_disable;
uniform vec2 glow_origin = vec2(0.0);
uniform vec2 glow_size = vec2(1.0);
uniform float glow_on = 0.0;  // 0 by day, 1 at night

// What the whole city throws back from the clouds: next to nothing under a lamp, but where none
// reaches, what stands about can still be told from the dark behind it.
const vec3 HAZE = vec3(0.34, 0.27, 0.21);

// To be multiplied with the color of what it falls on.
vec3 street_glow(vec2 p) {
	return glow_on > 0.0 ? texture(glow_map, (p - glow_origin) / glow_size).rgb * glow_on * 3.4 : vec3(0.0);
}

// The same for things that stand about.
vec3 street_glow_on_things(vec2 p) {
	return glow_on > 0.0 ? street_glow(p) + HAZE * glow_on : vec3(0.0);
}
