shader_type spatial;
render_mode cull_disabled, depth_draw_never;
// The paint on the roadway and the manhole covers (scripts/world/ground.gd's marks): years old,
// worn away where the tires run and cracked with the asphalt under it.

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/glow.gdshaderinc"

varying vec3 wpos;
varying vec2 mark;  // kind, number

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	mark = vec2(COLOR.r * 10.0, COLOR.g);
}

void fragment() {
	vec2 p = wpos.xz;
	float fw = max(length(fwidth(p)) * 0.6, 0.0005);
	// Along the street a pixel covers much more ground than across it: each way has its own.
	float fx = max(fwidth(UV.x), 0.0005);
	float fy = max(fwidth(UV.y), 0.0005);
	int kind = int(mark.x + 0.5);
	vec3 c = vec3(0.50, 0.49, 0.45);
	float a = 0.0;
	float ends = clamp((UV2.x * 0.5 - abs(UV.x)) / fx + 0.5, 0.0, 1.0);
	if (kind == 6) {
		float r = length(UV);
		float iron = clamp((0.40 - r) / fw + 0.5, 0.0, 1.0);
		float ang = atan(UV.y, UV.x);
		float near = 1.0 - smoothstep(0.012, 0.05, fw);
		float rings = smoothstep(0.35, 0.65, abs(fract(r / 0.09) - 0.5) * 2.0);
		float spokes = step(0.5, fract(ang * 12.0 / 6.2831 + floor(r / 0.09) * 0.5));
		float knobs = mix(0.5, max(rings, spokes), near);
		c = vec3(0.085, 0.078, 0.07) * mix(0.55, 1.35, knobs);
		c = mix(c, vec3(0.03), line_at(r - 0.36, 0.012, fw));
		// The collar of fresh asphalt round it.
		float collar = clamp((0.43 - max(abs(UV.x), abs(UV.y))) / fw + 0.5, 0.0, 1.0);
		a = max(iron, collar * 0.55);
		c = mix(vec3(0.04), c, iron);
		ALBEDO = c * mix(1.0, 0.7, wetness);
		ALPHA = a;
		ROUGHNESS = mix(0.55, 0.25, wetness);
		METALLIC = 0.5 * iron;
	} else {
		float w = UV2.y * 0.5;
		if (kind == 0) {  // zebra: bars along the street, two feet and two feet
			float at = fract(UV.y / 1.22 + 0.25) * 1.22 - 0.61;
			a = mix(line_at(at, 0.3, fy), 0.5, smoothstep(0.5, 1.2, fy)) * ends * step(abs(UV.y), w);
		} else if (kind == 1) {
			a = max(line_at(UV.x - UV2.x * 0.5 + 0.17, 0.15, fx), line_at(UV.x + UV2.x * 0.5 - 0.17, 0.15, fx)) * step(abs(UV.y), w);
		} else if (kind == 2) {
			a = line_at(UV.x, 0.2, fx) * step(abs(UV.y), w);
		} else if (kind == 3) {
			a = line_at(UV.y, w, fy) * ends;
		} else if (kind == 4) {
			float at = fract(UV.x / 9.0) * 9.0;
			float dash = clamp(min(at, 3.2 - at) / fx + 0.5, 0.0, 1.0);
			a = line_at(UV.y, w, fy) * mix(dash, 0.35, smoothstep(3.0, 9.0, fx)) * ends;
		} else {  // a double yellow line
			a = max(line_at(UV.y - 0.13, 0.055, fy), line_at(UV.y + 0.13, 0.055, fy)) * ends;
			c = vec3(0.47, 0.32, 0.07);
		}
		float worn = vnoise(p * 1.7) * 0.45 + vnoise(p * 6.0) * 0.3 + vnoise(p * vec2(23.0, 19.0)) * 0.25;
		float age = mix(0.3, 0.52, mark.y);
		float left = smoothstep(age - 0.1, age + 0.13, mix(worn, 0.5, smoothstep(0.1, 0.5, fw)));
		ALBEDO = c * mix(0.75, 1.0, vnoise(p * 0.5)) * mix(1.0, 0.75, wetness);
		ALPHA = a * left * 0.82;
		ROUGHNESS = mix(0.75, 0.4, wetness);  // paint never mirrors like a puddle
	}
	EMISSION = ALBEDO * street_glow(p);
}
