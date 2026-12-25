shader_type spatial;
// The trim of a car (scripts/cars.gd): chrome, lamps, tires and seats out of one picture, and the
// number plates, which are lettered here: every car has a number of its own and the same material.

uniform sampler2D trim_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D letters_tex : filter_linear_mipmap_anisotropic, repeat_disable;  // 10 x 3: 0 to 9, then LETTERS
uniform vec3 paper : source_color = vec3(0.83, 0.81, 0.73);
uniform vec3 ink : source_color = vec3(0.09, 0.125, 0.275);
instance uniform int plate = 0;  // Cars.plate_of()

const vec4 PLATE = vec4(1794.0, 1794.0, 252.0, 124.0) / 2048.0;  // where the plates are in the picture

void fragment() {
	vec2 q = (UV - PLATE.xy) / PLATE.zw;  // 0 to 1 across the plate and down it
	vec2 dx = dFdx(q);
	vec2 dy = dFdy(q);
	vec3 c = texture(trim_tex, UV).rgb;
	if (all(greaterThan(q, vec2(-0.01))) && all(lessThan(q, vec2(1.01)))) {
		// Three letters, half a gap, four digits, each in a cell of the same width.
		vec2 cell = vec2(0.112, 0.70);
		vec2 p = (q - vec2(0.08, 0.15)) / cell;
		int at = int(floor(p.x));
		if (at >= 3) {
			p.x -= 0.5;
			at = p.x < 3.0 ? -1 : int(floor(p.x));
		}
		float dark = 0.0;
		if (at >= 0 && at < 7 && p.y > 0.0 && p.y < 1.0) {
			int left = plate;
			int sign_no = 0;
			for (int k = 6; k >= at; k--) {
				int many = k >= 3 ? 10 : 20;
				sign_no = left % many + (k >= 3 ? 0 : 10);
				left /= many;
			}
			vec2 grid = vec2(0.1, 1.0 / 3.0);
			vec2 on = (vec2(float(sign_no % 10), float(sign_no / 10)) + vec2(fract(p.x), p.y)) * grid;
			dark = textureGrad(letters_tex, on, dx / cell * grid, dy / cell * grid).r;
		}
		// The rim, a line as wide as a pixel at least and fainter for it.
		vec2 fw = max(abs(dx) + abs(dy), vec2(0.0005));
		vec2 rim = clamp((0.045 - abs(min(q, 1.0 - q) - 0.03) * vec2(2.0, 1.0)) / 0.045, 0.0, 1.0);
		dark = max(dark, max(rim.x, rim.y) * clamp(0.05 / max(fw.x, fw.y), 0.0, 1.0));
		c = mix(paper, ink, dark);
	}
	ALBEDO = c;
	ROUGHNESS = 0.5;
}
