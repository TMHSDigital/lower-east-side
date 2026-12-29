shader_type spatial;
render_mode cull_back;
// What one sees of a room through an open window (scripts/world/fuller.gd): bare walls, a door to a
// lit hall at the back and a piece of furniture, traced from the camera into the wall. COLOR is the
// light in there and, as its alpha, the room's own number. Nobody has the lamp by the window on, but
// it is never pitch dark: light comes in from the hall, the kitchen or a television.

#include "res://shaders/glow.gdshaderinc"

varying vec3 at;
varying vec3 look;
varying flat vec4 light;

void vertex() {
	at = VERTEX;
	look = VERTEX - (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	light = COLOR;
}

void fragment() {
	const float DEEP = 3.6;
	vec3 d = normalize(look);
	d.z = min(d.z, -0.02);
	float own = light.a;
	float left = -0.7 - 1.3 * fract(own * 7.0);
	// How far to the back, a side and the ceiling or the floor.
	float back = (-DEEP - at.z) / d.z;
	float side = ((d.x > 0.0 ? left + 3.2 : left) - at.x) / (abs(d.x) < 1e-4 ? 1e-4 : d.x);
	float flat_ = ((d.y > 0.0 ? 1.75 : -0.85) - at.y) / (abs(d.y) < 1e-4 ? 1e-4 : d.y);
	float s = min(back, min(side, flat_));
	vec3 p = at + d * s;
	vec3 paper = mix(vec3(0.42, 0.36, 0.26), mix(vec3(0.26, 0.36, 0.34), vec3(0.42, 0.27, 0.24), step(0.66, own)), step(0.33, own));
	float door = left + 0.5 + 1.7 * fract(own * 13.0);  // its middle
	float from_door = distance(p, vec3(door, 0.2, -DEEP));
	vec3 c = paper;
	float lit = 0.10 + 0.55 / (1.0 + from_door * from_door);
	if (s == back) {
		float open = step(abs(p.x - door), 0.42) * step(p.y, 1.2);
		float frame = step(abs(p.x - door), 0.50) * step(p.y, 1.28) - open;
		c = mix(paper, vec3(0.45, 0.42, 0.36), frame);
		lit = mix(lit * 0.55, 1.0, open);
		c = mix(c, vec3(0.55, 0.50, 0.42), open);
		// A dresser or the end of a bed beside it.
		float chest = step(abs(p.x - door - (own < 0.5 ? 1.0 : -1.0)), 0.45) * step(p.y, mix(-0.35, 0.25, fract(own * 5.0)));
		c = mix(c, vec3(0.06, 0.04, 0.03), chest);
	} else if (s == flat_) {
		c = d.y > 0.0 ? vec3(0.42) : vec3(0.13, 0.08, 0.05);
	}
	// By day what falls in through the window is all there is to see by.
	vec3 day = c * vec3(0.10, 0.11, 0.12) / (1.0 + 0.5 * p.z * p.z);
	ALBEDO = vec3(0.0);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	EMISSION = mix(day, c * light.rgb * lit * mix(0.45, 0.9, fract(own * 3.0)), glow_on);
}
