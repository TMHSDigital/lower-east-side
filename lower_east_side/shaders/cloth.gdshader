shader_type spatial;
render_mode cull_disabled;
// A garment: its own picture, or a light gray one times a color. The inside is the same
// cloth in the shade, so a sleeve seen from within, with the arm up, is no black hole.
uniform sampler2D pic : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D bumps : hint_normal, filter_linear_mipmap_anisotropic;
uniform vec4 color : source_color = vec4(1.0);
uniform float push = 0.0;  // metres the cloth is wider all around
uniform float rough : hint_range(0.0, 1.0) = 0.9;

void vertex() {
	VERTEX += NORMAL * push;
}

void fragment() {
	float inside = FRONT_FACING ? 1.0 : 0.6;
	ALBEDO = texture(pic, UV).rgb * color.rgb * inside;
	NORMAL_MAP = texture(bumps, UV).rgb;
	ROUGHNESS = rough;
	SPECULAR = 0.5 * inside;
}
