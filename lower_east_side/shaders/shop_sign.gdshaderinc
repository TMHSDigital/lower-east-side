// Signs, awnings, posters and house doors (scripts/world/shop_front.gd). COLOR: red 1 has tubes behind it
// and glows at night, green 1 dissolves right before the camera, blue 0 shows a piece of `picture`,
// 1 is a board painted here: CUSTOM1 its paint and how worn it is, CUSTOM2 the color of its letters and
// how they are set (0 plain, 0.5 with a shadow, 1 with an outline), CUSTOM0 where in `lines` (0 to 1: left,
// top, right, bottom) they are. In a CUT one with alpha 0 only the letters are there.

#include "res://shaders/glow.gdshaderinc"
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D lines : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D wear : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 lines_size = vec2(2048.0, 3712.0);
uniform float spread = 6.0;  // dots from a letter's edge until `lines` is black or white
uniform float wetness = 0.0;

varying vec3 wpos;
varying flat vec4 spot;
varying flat vec4 paper;
varying flat vec4 ink;
varying flat vec3 face;

vec3 linear(vec3 c) {
	return pow(clamp(c, 0.0, 1.0), vec3(2.2));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	face = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
	spot = CUSTOM0;
	paper = vec4(linear(CUSTOM1.rgb), CUSTOM1.a);
	ink = vec4(linear(CUSTOM2.rgb), CUSTOM2.a);
}

// How much of a dot is inside a letter that is `fat` dots of the sheet fatter; `sharp`: screen dots to one of it.
float letter(vec2 at, vec4 where, float fat, float sharp) {
	vec2 in_it = step(where.xy, at) * step(at, where.zw);
	return clamp(((texture(lines, at).r - 0.5) * 2.0 * spread + fat) * sharp + 0.5, 0.0, 1.0) * in_it.x * in_it.y;
}

void fragment() {
	vec4 c;
	if (COLOR.b > 0.5) {
		vec2 along = vec2(dot(wpos.xz, normalize(vec2(-face.z, face.x) + vec2(1e-5, 0.0))), wpos.y);
		vec3 w = texture(wear, along * 0.31).rgb;
		c = vec4(paper.rgb, 1.0);
		// Paint gone in flakes, down to the gray board.
		float flake = texture(wear, along * 0.83 + 0.4).g;
		float gone = smoothstep(1.0 - paper.a * 0.16, 1.0 - paper.a * 0.16 + 0.03, flake * 0.7 + w.g * 0.3 + 0.08);
		float cover = 0.0;
		if (spot.z > 0.0) {
			vec2 dots = fwidth(UV * lines_size);
			float sharp = clamp(1.4 / max(dots.x + dots.y, 0.0001), 0.16, 8.0);
			if (ink.a > 0.25) {
				float under = ink.a > 0.75 ? letter(UV, spot, 3.4, sharp) : letter(UV - vec2(2.6, 2.6) / lines_size, spot, 0.6, sharp);
				c.rgb = mix(c.rgb, ink.a > 0.75 ? vec3(0.012, 0.009, 0.008) : c.rgb * 0.22, under);
				c.a = under;
			} else {
				c.a = 0.0;
			}
			cover = letter(UV, spot, 0.0, sharp);
			c.rgb = mix(c.rgb, ink.rgb, cover);
			c.a = max(c.a, cover);
		}
		c.rgb = mix(c.rgb, vec3(0.19, 0.155, 0.115), gone * 0.8 * step(0.01, paper.a));
		// Soot: in clouds, and run down from above.
		float streaks = texture(wear, vec2(along.x * 0.9, along.y * 0.12)).b;
		c.rgb *= mix(1.0, 0.62, clamp(w.r * w.r * 0.55 + streaks * streaks * 0.45, 0.0, 1.0) * mix(0.75, 1.0, paper.a));
	} else {
		c = texture(picture, UV);
	}
#ifdef CUT
	float near = COLOR.g > 0.5 ? smoothstep(1.8, 3.6, distance(wpos, CAMERA_POSITION_WORLD)) : 1.0;
	if ((c.a < 0.5 && COLOR.a < 0.5) || near < fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) + 0.001) {
		discard;
	}
	c.rgb *= FRONT_FACING ? 1.0 : 0.55;
#endif
	// Paper, cloth and paint in the sun are never as bright as the picture of them.
	vec3 col = c.rgb * 0.72;
	ALBEDO = col * mix(1.0, 0.8, wetness) * mix(1.0, 0.5, COLOR.r * glow_on);
	float high = clamp((wpos.y - 2.0) / 3.2, 0.0, 9.0);
	// A box with its tubes on hardly shows the lamp over it, and never burns out to white.
	EMISSION = not_burnt(col * street_glow(wpos.xz) * mix(0.9, 0.12, COLOR.r) / (1.0 + high * high), 0.13, 0.27) + col * COLOR.r * glow_on * 0.75;
	ROUGHNESS = mix(mix(0.8, 0.35, COLOR.r), 0.35, wetness * 0.6);
	SPECULAR = 0.3;
}
