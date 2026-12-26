shader_type spatial;
// The brake lights by day (scripts/cars.gd, tail_lamps): the car's own tail lamps, lit from
// inside, so they have the lamp's own shape and ribs. What is not red in the picture stays dark.

uniform sampler2D trim_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void vertex() {
	VERTEX += NORMAL * 0.004;
}

void fragment() {
	vec3 c = texture(trim_tex, UV).rgb;
	float red = smoothstep(0.02, 0.10, c.r - max(c.g, c.b) * 1.35);
	if (red < 0.05) {
		discard;
	}
	float ribs = clamp(c.r / 0.22, 0.45, 1.25);
	ALBEDO = c;
	EMISSION = vec3(1.0, 0.055, 0.03) * ribs * red * 1.25;
	ROUGHNESS = 0.3;
}
