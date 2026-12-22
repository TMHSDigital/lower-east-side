shader_type spatial;
render_mode cull_disabled;
// Streets and sidewalks. COLOR.r below 0.45 marks asphalt; everything else is concrete sidewalk,
// but for two marks: far greener than red is grass, far redder than blue the promenade's boards.
// The ground plane has no vertex colour (white), so it reads as sidewalk.

uniform sampler2D asphalt_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D concrete_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_asphalt = false;
uniform bool has_concrete = false;
uniform bool use_vertex_color = true;
uniform float asphalt_tile = 4.0;
uniform float concrete_tile = 3.0;
uniform float slab = 1.5;   // sidewalk slab size in metres
// 0 dry, 1 soaked (set by weather.gd): darker, glossier, with puddles on the asphalt.
uniform float wetness : hint_range(0.0, 1.0) = 0.0;
// 0 dry, 1 pouring (weather.gd): rings spreading on the puddles while it rains.
uniform float raining : hint_range(0.0, 1.0) = 0.0;

varying vec3 wpos;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
varying float vcol;
varying vec2 kind;  // x: grass, y: boards
varying vec2 ruv;
varying float hw;
varying float edge_line;  // 1 on the FDR: its solid lines run along the edges, with no parking lanes

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vcol = COLOR.r;
	kind = vec2(step(0.3, COLOR.g - COLOR.r), step(0.3, COLOR.r - COLOR.b));
	ruv = UV;
	hw = UV2.x;
	edge_line = UV2.y;
}

void fragment() {
	bool asphalt = use_vertex_color && vcol < 0.45;
	vec2 p = wpos.xz;
	if (use_vertex_color && kind.x > 0.5) {
		// Mown grass: broad patches, and fine blades near by that blur away with distance.
		float near = 1.0 - smoothstep(0.02, 0.2, fwidth(p.x) + fwidth(p.y));
		float n = vnoise(p * 0.12) * 0.6 + vnoise(p * 0.9) * 0.4;
		vec3 c = mix(vec3(0.055, 0.085, 0.025), vec3(0.095, 0.125, 0.04), n);
		c *= 1.0 + (vnoise(p * vec2(23.0, 19.0)) - 0.5) * 0.7 * near;
		ALBEDO = c * mix(1.0, 0.7, wetness);
		ROUGHNESS = mix(0.95, 0.6, wetness);
		SPECULAR = 0.2;
	} else if (use_vertex_color && kind.y > 0.5) {
		// Weathered planks, 0.18 m wide.
		float at = (p.x + p.y * 0.35) / 0.18;
		float fine = 1.0 - smoothstep(0.1, 0.6, fwidth(at));
		float gap = (1.0 - step(0.08, fract(at))) * fine;
		vec3 c = mix(vec3(0.17, 0.135, 0.10), vec3(0.24, 0.20, 0.155), mix(0.5, hash(vec2(floor(at), 3.0)), fine));
		ALBEDO = c * (1.0 - 0.6 * gap) * mix(1.0, 0.6, wetness);
		ROUGHNESS = mix(0.9, 0.6, wetness);
		SPECULAR = 0.3;
	} else if (asphalt) {
		vec3 c = vec3(0.13, 0.13, 0.135);
		if (has_asphalt) {
			c = texture(asphalt_tex, p / asphalt_tile).rgb * 0.8;
		}
		float rough = 0.9;
		float puddle = 0.0;
		if (wetness > 0.001) {
			// Puddles gather in patches, and only once the street is properly wet.
			// The edge widens with distance (fwidth), so far puddles blur rather than speckle.
			float n = vnoise(p * 0.3) * 0.75 + vnoise(p * 1.1) * 0.25;
			float aa = fwidth(n) * 1.5;
			puddle = smoothstep(0.57 - aa, 0.72 + aa, n);
			puddle *= smoothstep(0.3, 0.9, wetness);
			// Wet asphalt goes darker; the gloss and the reflections do the rest.
			c *= mix(1.0, 0.6, wetness);
			c *= 1.0 - 0.25 * puddle;
			rough = mix(mix(rough, 0.25, wetness), 0.05, puddle);
		}
		// Lane paint is laid after the asphalt darkens, so it stays readable in the wet.
		if (hw > 4.0) {
			float along = ruv.x;
			float across = ruv.y;
			// Dashed white lane line down the middle, solid lines marking the parking lanes.
			float dash = step(fract(along / 6.0), 0.5);
			float centre = (1.0 - step(0.06, abs(across))) * dash;
			float park = 1.0 - step(0.06, abs(abs(across) - (hw - mix(2.5, 0.5, edge_line))));
			float m = max(centre, park);
			c = mix(c, vec3(0.75, 0.74, 0.7) * mix(1.0, 0.8, wetness), m * 0.85);
			rough = mix(rough, max(rough, 0.45), m);  // paint never mirrors like a puddle
			puddle *= 1.0 - m;
		}
		if (raining > 0.01 && puddle > 0.01) {
			// One ring at a time in each 0.5 m cell, at a random spot and phase, spreading
			// and fading over a second: it only bends the normal, so it shows in the gloss.
			vec2 q = p * 2.0;
			vec2 cell = floor(q);
			vec2 d = fract(q) - 0.5 - (vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5) * 0.5;
			float t = fract(TIME * 1.3 + hash(cell));
			float r = length(d);
			float ring = sin((r - t * 0.45) * 60.0) * smoothstep(0.06, 0.0, abs(r - t * 0.45)) * (1.0 - t);
			vec2 g = d / max(r, 0.001) * ring * 0.35 * raining * puddle;
			NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(g.x, 1.0, g.y)), 0.0)).xyz);
		}
		ALBEDO = c;
		ROUGHNESS = rough;
		SPECULAR = mix(0.5, 0.9, wetness);
	} else {
		vec3 c = vec3(0.32, 0.31, 0.29);
		if (has_concrete) {
			c = texture(concrete_tex, p / concrete_tile).rgb * 0.6;
		}
		// Slab joints.
		vec2 g = abs(fract(p / slab) - 0.5);
		float joint = 1.0 - step(0.015, 0.5 - max(g.x, g.y));
		c *= 1.0 - 0.35 * joint;
		// Wet concrete darkens a little less than asphalt and stays duller.
		c *= mix(1.0, 0.65, wetness);
		ALBEDO = c;
		ROUGHNESS = mix(0.85, 0.4, wetness);
	}
}
