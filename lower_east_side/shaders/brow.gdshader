shader_type spatial;
// Eyebrows: the picture gives the hairs' shape, and the color comes from the hair on the head.
render_mode cull_disabled;
uniform sampler2D pic : source_color, filter_linear_mipmap_anisotropic;
uniform vec4 color : source_color = vec4(0.02, 0.012, 0.008, 1.0);

void fragment() {
	ALBEDO = color.rgb;
	ALPHA = texture(pic, UV).a;
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
}
