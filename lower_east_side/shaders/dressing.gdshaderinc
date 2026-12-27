// What stands about on the sidewalk and hangs over it (scripts/world/dressing.gd).
// 0 props with their picture, 1 awnings in the instance's color, 2 lit signs, 3 water tanks.

#include "res://shaders/glow.gdshaderinc"
uniform int what = 0;
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float wetness = 0.0;

varying vec3 wpos;
varying float up;  // how far a face looks up, to the lamps
varying vec3 here;
varying flat vec4 own;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	here = VERTEX;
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

// The folds of a trash bag at p on it: ridges that run up to the knot, crossed by finer ones.
float creases(vec3 p) {
	float a = atan(p.z, p.x);
	float up_ = p.y * 5.0;
	float one = abs(vnoise(vec2(a * 3.2 + own.r * 40.0, up_ * 0.55)) - 0.5) * 2.0;
	float two = abs(vnoise(p.xy * 11.0 + p.z * 7.0 + own.r * 20.0) - 0.5) * 2.0;
	return one * 0.75 + two * 0.45;
}

void fragment() {
	vec3 c;
	vec3 shine = vec3(0.0);
	float rough = 0.8;
	vec3 lit = vec3(0.0);  // the color the lamps' light meets, where it isn't the same
	if (what == 0) {
		c = texture(picture, UV).rgb * mix(0.8, 1.1, own.r);
		bool bag = UV.x < 0.333 && UV.y < 0.5;
		if (bag) {
			// Black film, drawn tight in creases to the knot.
			c = vec3(0.010, 0.010, 0.012) + 0.035 * dot(c, vec3(0.33));
			float near = 1.0 - smoothstep(10.0, 24.0, distance(wpos, CAMERA_POSITION_WORLD));
			// With MSAA an edge pixel can be shaded for a point just outside its triangle, where the
			// normal runs past its ends and is longer than 1. pow(1.3, 60.0) is more than a pixel
			// holds, and the night bloom spreads that one pixel into a white ball.
			vec3 n = normalize((inverse(VIEW_MATRIX) * vec4(NORMAL, 0.0)).xyz);
			if (near > 0.0) {
				float d = 0.012;
				float h0 = creases(here);
				vec3 g = vec3(creases(here + vec3(d, 0, 0)), creases(here + vec3(0, d, 0)), creases(here + vec3(0, 0, d))) - h0;
				g = mat3(MODEL_MATRIX) * g / d;
				n = normalize(n - (g - n * dot(g, n)) * 0.055 * near);
				NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
			}
			if (glow_on > 0.0) {
				// The lamps are light on a map (glow.gdshaderinc) and shine on nothing. Where it gets
				// brighter is where they stand: a soft sheen, and small lights on the creases.
				vec3 at = street_glow_on_things(wpos.xz);
				float l = dot(at, vec3(0.33));
				vec2 to = vec2(dot(street_glow(wpos.xz + vec2(2.0, 0.0)), vec3(0.33)), dot(street_glow(wpos.xz + vec2(0.0, 2.0)), vec3(0.33))) - l;
				vec3 lamp = normalize(vec3(to.x, 0.55 * length(to) + 0.15 * l + 0.001, to.y));
				float s = clamp(dot(n, normalize(lamp + normalize(CAMERA_POSITION_WORLD - wpos))), 0.0, 1.0);
				shine = mix(at, vec3(l), 0.65) * (0.034 * pow(s, 5.0) + 0.17 * pow(s, 60.0));
				// Film this thin isn't quite black with a light on it.
				lit = vec3(0.034, 0.033, 0.036) / (1.0 + 2.0 * l);
			}
		}
		rough = bag ? 0.36 : 0.75;
	} else if (what == 1) {
#ifdef AWNING
		// One right in front of the camera dissolves, so that standing under it hides nothing.
		float near = smoothstep(1.8, 3.6, distance(wpos, CAMERA_POSITION_WORLD));
		if (near < fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) + 0.001) {
			discard;
		}
#endif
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
		EMISSION = (c + lit) * (what == 0 ? 0.45 + 0.55 * clamp(up, 0.0, 1.0) : 1.0) * (what == 0 ? street_glow_on_things(wpos.xz) : street_glow(wpos.xz)) * 0.9 / (1.0 + pow(clamp((wpos.y - 2.0) / 3.2, 0.0, 9.0), 2.0)) + shine;
	}
	ROUGHNESS = mix(rough, 0.35, wetness * 0.7);
}
