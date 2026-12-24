shader_type spatial;
// The skin picture times a tone, with short hair roots painted on the scalp in the hair's color.
uniform sampler2D skin : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D scalp : hint_default_black, filter_linear_mipmap_anisotropic;
uniform vec4 tone : source_color = vec4(1.0);
uniform vec4 hair : source_color = vec4(0.05, 0.04, 0.035, 1.0);
uniform float roots : hint_range(0.0, 1.0) = 0.0;  // 0 shaved, 0.9 under a hairstyle

// For a figure being changed in the creator: 1 for each body point that clothes lie over, by the
// point's number (look.gd). Where all of a triangle's points are hidden it isn't drawn.
uniform sampler2D hidden : hint_default_black, filter_nearest;
varying float under;

void vertex() {
	under = textureLod(hidden, vec2(UV2.x, 0.5), 0.0).r;
}

void fragment() {
	if (under > 0.999) {
		discard;
	}
	vec3 c = texture(skin, UV).rgb * tone.rgb;
	// The pictures were taken in bright light: pale skin would be bleached in the game's sun.
	c /= 1.0 + 2.4 * max(dot(c, vec3(0.2126, 0.7152, 0.0722)) - 0.12, 0.0);
	ALBEDO = mix(c, hair.rgb * 0.7, texture(scalp, UV).r * roots);
	ROUGHNESS = 0.62;
	SPECULAR = 0.4;
}
