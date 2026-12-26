shader_type spatial;
render_mode cull_disabled, depth_draw_never;
// Bars and wire on flat pieces: fire escapes and chain-link (scripts/world/dressing.gd). UV is
// meters on the piece, UV2 its size, COLOR.r which pattern: 0 a railing, 0.2 a grating, 0.4 a
// flight of steps, 0.6 chain-link, 0.8 solid iron. What is thinner than a pixel gets fainter
// instead of breaking up.

uniform vec3 iron : source_color = vec3(0.09, 0.086, 0.085);
#include "res://shaders/glow.gdshaderinc"

varying flat float kind;
varying vec3 wpos;

void vertex() {
	kind = COLOR.r;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	if (determinant(mat3(MODEL_MATRIX)) < 0.0) {  // every other floor is mirrored, and its light with it
		NORMAL = -NORMAL;
	}
}

float bar(float x, float each, float half_w, float fw) {
	float d = abs(fract(x / each) - 0.5) * each;
	float thin = clamp((half_w - d) / fw + 0.5, 0.0, 1.0) * min(1.0, 2.0 * half_w / fw);
	return mix(thin, 2.0 * half_w / each, smoothstep(0.35, 0.8, fw / each));
}

void fragment() {
	vec2 fw = max(fwidth(UV), vec2(0.0005));
	float a = 1.0;
	vec3 c = iron;
	float edge = 1.0 - step(0.03, min(min(UV.x, UV2.x - UV.x), min(UV.y, UV2.y - UV.y)));
	if (kind < 0.1) {
		a = max(max(bar(UV.x, 0.14, 0.014, fw.x), edge), step(abs(UV.y - UV2.y * 0.5), 0.012));
	} else if (kind < 0.3) {
		a = max(bar(UV.y, 0.055, 0.012, fw.y), max(edge, bar(UV.x, 0.8, 0.02, fw.x)));
	} else if (kind < 0.5) {
		a = max(bar(UV.y, 0.27, 0.06, fw.y), step(min(UV.x, UV2.x - UV.x), 0.035));
		c = iron * 0.6;
	} else if (kind < 0.7) {
		vec2 d = vec2(UV.x + UV.y, UV.x - UV.y);
		vec2 fd = max(fwidth(d), vec2(0.0005));
		a = max(max(bar(d.x, 0.085, 0.0035, fd.x), bar(d.y, 0.085, 0.0035, fd.y)), edge);
		a = max(a, step(abs(fract(UV.x / 2.4) - 0.5) * 2.4, 0.03));
		c = vec3(0.17, 0.17, 0.165);
	}
	float rust = fract(sin(dot(floor(wpos.xz * 3.0) + floor(wpos.y * 2.0), vec2(12.99, 78.23))) * 437.5);
	ALBEDO = mix(c, vec3(0.13, 0.06, 0.035), smoothstep(0.6, 1.0, rust) * 0.6);
	EMISSION = ALBEDO * street_glow(wpos.xz) * 0.7 / (1.0 + pow(clamp((wpos.y - 2.0) / 3.2, 0.0, 9.0), 2.0));
	ROUGHNESS = 0.7;
	SPECULAR = kind > 0.5 && kind < 0.7 ? 0.5 : 0.06;  // dull black, like the bars near by (BLACK_IRON)
	ALPHA = a;
}
