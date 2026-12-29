shader_type spatial;
// The turn signals (scripts/cars.gd, signal_lamps): the car's own lamps, lit amber from inside, so
// they have the lamp's own shape and ribs.

uniform sampler2D trim_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 amber : source_color = vec3(1.0, 0.45, 0.0);
uniform float night = 0.0;

// Drawn where the glass is, but over what is this far in front of it (m): the head and tail lights
// lit after dark (traffic_car.gd, car_lights) stand a little out of the car.
const float OVER_DAY = 0.01;
const float OVER_NIGHT = 0.1;

void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(at, 1.0);
	vec4 nearer = PROJECTION_MATRIX * vec4(at * (1.0 - min(mix(OVER_DAY, OVER_NIGHT, night) / length(at), 0.5)), 1.0);
	POSITION.z = nearer.z / nearer.w * POSITION.w;
}

void fragment() {
	vec3 c = texture(trim_tex, UV).rgb;
	float ribs = clamp(max(c.r, max(c.g, c.b)) / 0.35, 0.6, 1.2);
	ALBEDO = amber * 0.25;
	// Harder after dark, and redder, or the glow turns it lemon yellow.
	EMISSION = amber * vec3(1.0, mix(1.0, 0.5, night), 1.0) * ribs * mix(1.0, 3.0, night);
	ROUGHNESS = 0.4;
}
