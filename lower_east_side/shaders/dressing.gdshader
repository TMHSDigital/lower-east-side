shader_type spatial;
render_mode cull_disabled;
// What stands about on the sidewalk and hangs over it (scripts/world/dressing.gd).
// 0 props with their picture, 1 awnings in the instance's color, 2 lit signs, 3 water tanks.

#include "res://shaders/glow.gdshaderinc"
uniform int what = 0;
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float wetness = 0.0;

varying vec3 wpos;
varying float up;  // how far a face looks up, to the lamps
varying flat vec4 own;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	own = COLOR;
	up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}

float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	vec3 c;
	float rough = 0.8;
	if (what == 0) {
		c = texture(picture, UV).rgb * mix(0.8, 1.1, own.r);
		bool bag = UV.x < 0.333 && UV.y < 0.5;
		c = bag ? mix(c, vec3(0.018, 0.018, 0.021), 0.75) : c;
		rough = bag ? 0.42 : 0.75;
	} else if (what == 1) {
		// One right in front of the camera dissolves, so that standing under it hides nothing.
		float near = smoothstep(1.8, 3.6, distance(wpos, CAMERA_POSITION_WORLD));
		if (near < fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) + 0.001) {
			discard;
		}
		c = own.rgb;
		float stripe = step(0.5, fract(UV.x * 7.0)) * step(0.5, own.a);
		c = mix(c, vec3(0.33, 0.31, 0.26), stripe);
		float dirt = vnoise(wpos.xz * 1.3) * 0.5 + vnoise(vec2(UV.x * 40.0, UV.y * 2.0)) * 0.5;
		c *= mix(1.0, 0.45, smoothstep(0.35, 0.8, dirt));
		c *= FRONT_FACING ? 1.0 : 0.6;
	} else if (what == 2) {
		c = texture(picture, vec2((floor(own.r * 8.0) + UV.x) / 8.0, UV.y)).rgb;
		EMISSION = c * c * mix(0.35, 3.2, glow_on);
		c *= 0.5;
		rough = 0.4;
	} else {
		float board = hash(vec2(floor(UV.x * 26.0), own.r * 50.0));
		c = mix(vec3(0.085, 0.066, 0.05), vec3(0.15, 0.125, 0.1), board) * mix(0.6, 1.1, vnoise(vec2(UV.x * 30.0, wpos.y * 0.7)));
		c *= 1.0 - 0.5 * step(0.93, fract(UV.y * 5.0));
	}
	ALBEDO = c * mix(1.0, 0.75, wetness);
	if (what != 2) {
		EMISSION = c * (what == 0 ? 0.35 + 0.65 * max(up, 0.0) : 1.0) * street_glow(wpos.xz) * 0.9 / (1.0 + pow(clamp((wpos.y - 2.0) / 3.2, 0.0, 9.0), 2.0));
	}
	ROUGHNESS = mix(rough, 0.35, wetness * 0.7);
}
