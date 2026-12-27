// Signs, awnings, posters and house doors (scripts/world/shop_front.gd), all from one picture.
// COLOR: red 1 has tubes behind it and glows at night, green 1 dissolves right before the camera.

#include "res://shaders/glow.gdshaderinc"
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float wetness = 0.0;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec4 c = texture(picture, UV);
#ifdef CUT
	float near = COLOR.g > 0.5 ? smoothstep(1.8, 3.6, distance(wpos, CAMERA_POSITION_WORLD)) : 1.0;
	if (c.a < 0.5 || near < fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) + 0.001) {
		discard;
	}
	c.rgb *= FRONT_FACING ? 1.0 : 0.55;
#endif
	// Paper, cloth and paint in the sun are never as bright as the picture of them.
	vec3 col = c.rgb * 0.72;
	ALBEDO = col * mix(1.0, 0.8, wetness) * mix(1.0, 0.5, COLOR.r * glow_on);
	float high = clamp((wpos.y - 2.0) / 3.2, 0.0, 9.0);
	// A box with its tubes on hardly shows the lamp over it, and never burns out to white.
	EMISSION = col * street_glow(wpos.xz) * mix(0.9, 0.12, COLOR.r) / (1.0 + high * high) + col * COLOR.r * glow_on * 0.75;
	ROUGHNESS = mix(mix(0.8, 0.35, COLOR.r), 0.35, wetness * 0.6);
	SPECULAR = 0.3;
}
