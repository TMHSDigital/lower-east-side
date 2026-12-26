// A small lamp right beside what it lights (over a shop's sign, by a door), worked out in the
// shader of the thing itself, so that it costs no light.

const vec3 BULB = vec3(1.0, 0.75, 0.48);

// To be multiplied with the color at p, which faces n. `reach`: meters to where nothing is left of it.
vec3 lamp_light(vec3 p, vec3 n, vec3 at, float reach) {
	vec3 to = at - p;
	float far = length(to);
	float left = clamp(1.0 - far / reach, 0.0, 1.0);
	return BULB * left * left * (0.2 + 0.8 * clamp(dot(n, to / max(far, 0.01)), 0.0, 1.0));
}
