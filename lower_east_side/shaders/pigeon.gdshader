shader_type spatial;
// Pigeons (scripts/pigeons.gd): every bird of every flock in one MultiMesh, so one
// draw call. The mesh marks its parts in UV.x (0 body, 1 head and neck, 2 left wing,
// 3 right wing); INSTANCE_CUSTOM animates them per bird:
//   x  head: -0.3..0.3 bobs it back and forth while walking, up to 1 pecks the ground
//   y  wing beat angle in radians while flying
//   z  how far the wings are open: 0 folded on the back, 1 spread
//   w  shade: one bird a little darker or paler than the next
render_mode cull_disabled;  // the wings and tail are single sheets

varying float shade;

vec3 pitch(vec3 v, float a) {  // about x: positive tips +z down towards -y
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x, v.y * c - v.z * s, v.y * s + v.z * c);
}

vec3 roll(vec3 v, float a) {  // about z: positive lifts +x up
	float c = cos(a);
	float s = sin(a);
	return vec3(v.x * c - v.y * s, v.x * s + v.y * c, v.z);
}

void vertex() {
	vec4 c = INSTANCE_CUSTOM;
	float part = UV.x;
	shade = c.w;
	if (part > 0.5 && part < 1.5) {
		vec3 neck = vec3(0.0, 0.17, 0.06);
		float a = c.x * 1.6;
		VERTEX = neck + pitch(VERTEX - neck, a);
		NORMAL = pitch(NORMAL, a);
	} else if (part > 1.5) {
		float side = part > 2.5 ? 1.0 : -1.0;
		vec3 hinge = vec3(0.05 * side, 0.16, 0.0);
		vec3 q = VERTEX - hinge;
		q.x *= mix(0.3, 1.0, c.z);  // folded wings tuck in against the flank
		float a = mix(-0.9, c.y, c.z) * side;
		VERTEX = hinge + roll(q, a);
		NORMAL = roll(NORMAL, a);
	}
}

void fragment() {
	// With MSAA an edge pixel can be shaded for a point just outside its triangle, where the
	// wings' shading runs below 0 or above 1. pow() of less than 0 is not a number, and the
	// night bloom spreads that pixel into a white ball.
	vec3 col = clamp(COLOR.rgb, 0.0, 1.0);
	ALBEDO = pow(col, vec3(2.2)) * shade;  // the mesh's colours are picked in sRGB
	ROUGHNESS = 0.85;
}
