shader_type spatial;
// The skin picture times a tone, with short hair roots painted on the scalp in the hair's color.
uniform sampler2D skin : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D scalp : hint_default_black, filter_linear_mipmap_anisotropic;
uniform vec4 tone : source_color = vec4(1.0);
uniform vec4 hair : source_color = vec4(0.05, 0.04, 0.035, 1.0);
uniform float roots : hint_range(0.0, 1.0) = 0.0;  // 0 shaved, 0.9 under a hairstyle

void fragment() {
	vec3 c = texture(skin, UV).rgb * tone.rgb;
	ALBEDO = mix(c, hair.rgb, texture(scalp, UV).r * roots);
	ROUGHNESS = 0.62;
	SPECULAR = 0.4;
}
