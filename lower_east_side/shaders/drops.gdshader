shader_type spatial;
render_mode cull_disabled, depth_draw_never, shadows_disabled;
// Drops and mist of an open hydrant (world/spray.gd). `streak` 1: thin, along the way they fly
// (the particle's own y axis); 0: a soft round puff that faces the camera.

uniform float streak = 1.0;
uniform float opacity = 0.7;
uniform vec3 tint : source_color = vec3(0.86, 0.92, 0.96);
varying float life;

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	vec3 to_cam = normalize(INV_VIEW_MATRIX[3].xyz - at);
	float size = length(MODEL_MATRIX[1].xyz);
	vec3 up = streak > 0.5 ? normalize(MODEL_MATRIX[1].xyz) : INV_VIEW_MATRIX[1].xyz;
	vec3 right = normalize(cross(up, to_cam));
	if (streak < 0.5) {
		up = normalize(cross(to_cam, right));
	}
	vec3 world = at + right * VERTEX.x * size + up * VERTEX.y * size;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(world, 1.0);
	NORMAL = normalize((inverse(MODEL_MATRIX) * vec4(to_cam * 0.4 + vec3(0.0, 1.0, 0.0), 0.0)).xyz);
	life = INSTANCE_CUSTOM.y;
}

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float shape = streak > 0.5 ? (1.0 - abs(q.x)) * (1.0 - q.y * q.y) : pow(max(1.0 - length(q), 0.0), 1.5);
	ALBEDO = tint;
	ROUGHNESS = 0.3;
	ALPHA = clamp(opacity * shape * smoothstep(0.0, 0.06, life) * smoothstep(1.0, 0.75, life), 0.0, 1.0);
}
