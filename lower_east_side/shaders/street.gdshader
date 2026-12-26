shader_type spatial;
render_mode cull_disabled;
// The roadway (scripts/world/ground.gd): old asphalt with utility cuts, tar seams and dirty
// gutters. Past the curb it runs on under the sidewalk, where it is only ever seen through the
// step between the two, and so is drawn as the curb's face.

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/glow.gdshaderinc"

uniform sampler2D asphalt_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_asphalt = false;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Squares cut open for the pipes and filled again: x how much of one is here, y its tone, z its edge.
vec3 cuts(vec2 q, vec2 cell, float share, float fw, float salt) {
	vec2 id = floor(q / cell);
	float r = hash(id + salt);
	if (r > share) {
		return vec3(0.0);
	}
	vec2 h = cell * 0.5 * vec2(mix(0.25, 0.9, hash(id + salt + 3.1)), mix(0.3, 0.8, hash(id + salt + 5.7)));
	vec2 off = (cell * 0.5 - h) * (vec2(hash(id + salt + 7.3), hash(id + salt + 9.9)) * 2.0 - 1.0);
	vec2 d = abs(q - (id + 0.5) * cell - off) - h;
	float b = max(d.x, d.y);
	return vec3(clamp(0.5 - b / fw, 0.0, 1.0), hash(id + salt + 11.0), line_at(b, 0.035, fw));
}

void fragment() {
	vec2 p = wpos.xz;
	float fw = max(length(fwidth(p)) * 0.6, 0.0005);
	float d = to_curb(p);
	vec2 q = by_street(p);
	float big = vnoise(p * 0.045);
	float mid = vnoise(p * 0.31 + 7.0);
	float grain = 0.4;
	if (has_asphalt) {
		// Twice, at sizes that don't fit each other, so no pattern repeats down a street.
		grain = texture(asphalt_tex, p / 3.7).g * 0.62 + texture(asphalt_tex, p.yx / 11.9 + 0.37).g * 0.55;
	}
	vec3 c = vec3(0.056, 0.057, 0.060) * (0.30 + 1.7 * grain) * mix(0.78, 1.18, big) * mix(0.9, 1.08, mid);
	float rough = 0.92;
	// Tires polish the lanes, and what drips from the cars darkens the middle of them.
	float lane = (d - 4.1) / 0.6;
	c *= 1.0 - 0.16 * exp(-lane * lane) * (0.5 + mid);

	vec3 cut = cuts(q, vec2(11.0, 4.6), 0.34, fw, 1.0);
	c = mix(c, vec3(mix(0.030, 0.105, cut.y)) * (0.6 + 0.9 * grain), cut.x * 0.8);
	vec3 trench = cuts(q, vec2(37.0, 5.3), 0.4, fw, 21.0);
	c = mix(c, vec3(mix(0.03, 0.08, trench.y)) * (0.6 + 0.9 * grain), trench.x * 0.65 * step(0.3, trench.y));
	float seam = max(cut.z, trench.z * step(0.3, trench.y)) * 0.7;
	// Cracks sealed with tar wander across it all.
	float n = vnoise(p * 0.33 + vec2(vnoise(p * 1.3), vnoise(p * 1.3 + 31.0)) * 0.5);
	float slope = length(vec2(dFdx(n), dFdy(n))) / fw;
	seam = max(seam, line_at((n - 0.5) / max(slope, 0.05), 0.022, fw) * smoothstep(0.10, 0.2, slope) * smoothstep(0.5, 0.62, vnoise(p * 0.09 + 50.0)) * 0.8);
	c = mix(c, vec3(0.013, 0.013, 0.014), seam * 0.85);
	rough = mix(rough, 0.45, seam);

	// The gutter: damp dirt against the curb, with scraps of paper and butts in it.
	float gutter = 1.0 - smoothstep(0.05, 0.95, d + (mid - 0.5) * 0.5);
	c *= mix(1.0, 0.48, gutter);
	vec2 bit = floor(p / 0.16);
	float turn = hash(bit + 8.0) * 3.14;
	vec2 at = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * (fract(p / 0.16) - 0.5);
	at.x += (vnoise(p * 60.0) - 0.5) * 0.12;  // torn, not cut
	vec2 half_size = vec2(mix(0.10, 0.30, hash(bit + 5.0)), mix(0.05, 0.16, hash(bit + 6.0)));
	vec2 beyond = (abs(at) - half_size) * 0.16;
	float scrap = step(0.955, hash(bit)) * clamp(0.5 - max(beyond.x, beyond.y) / fw, 0.0, 1.0);
	c = mix(c, vec3(mix(0.05, 0.24, hash(bit + 4.0))) * vec3(1.0, 0.92, 0.78), scrap * gutter * (1.0 - smoothstep(0.012, 0.04, fw)) * 0.75);

	// It never quite dries out: low spots stay damp, and the gutter with them.
	float low = vnoise(p * 0.3) * 0.75 + vnoise(p * 1.1) * 0.25;
	float damp = max(smoothstep(0.58, 0.72, low) * smoothstep(0.3, 0.6, big), gutter * 0.6);
	float wet = max(wetness, damp * 0.75);
	// The edge widens with distance, so far puddles blur rather than speckle.
	float aa = fw * 0.5;
	float puddle = smoothstep(0.57 - aa, 0.72 + aa, low + gutter * 0.12) * smoothstep(0.3, 0.9, wetness);
	puddle = max(puddle, smoothstep(0.72 - aa, 0.79 + aa, low) * smoothstep(0.42, 0.62, big));
	c *= mix(1.0, mix(0.40, 0.68, glow_on), wet) * (1.0 - 0.25 * puddle);
	rough = mix(mix(rough, 0.32, wet), 0.05, puddle);

	if (raining > 0.01 && puddle > 0.01) {
		// One ring at a time in each 0.5 m cell, at a random spot and phase, spreading
		// and fading over a second: it only bends the normal, so it shows in the gloss.
		vec2 r2 = p * 2.0;
		vec2 cell = floor(r2);
		vec2 e = fract(r2) - 0.5 - (vec2(hash(cell + 3.1), hash(cell + 7.7)) - 0.5) * 0.5;
		float t = fract(TIME * 1.3 + hash(cell));
		float r = length(e);
		float ring = sin((r - t * 0.45) * 60.0) * smoothstep(0.06, 0.0, abs(r - t * 0.45)) * (1.0 - t);
		vec2 g = e / max(r, 0.001) * ring * 0.35 * raining * puddle;
		NORMAL = normalize((VIEW_MATRIX * vec4(normalize(vec3(g.x, 1.0, g.y)), 0.0)).xyz);
	}
	c *= mix(0.55, 1.0, smoothstep(0.0, 0.16 + fw, d));  // no light gets into the corner
	float road = past(d);  // a pixel on the line gets some of both, or the line has steps
	if (road < 1.0) {
		vec3 face = vec3(0.155, 0.148, 0.135) * (0.6 + 0.6 * vnoise(q * vec2(1.7, 0.0) + 3.0)) * mix(1.0, 0.7, wetness);
		c = mix(face, c, road);
		rough = mix(0.9, rough, road);
	}
	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = mix(0.4, mix(0.6, 0.9, glow_on), wet);
	EMISSION = c * street_glow(p) * mix(1.0, 1.5, wet);
}
