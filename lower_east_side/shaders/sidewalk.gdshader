shader_type spatial;
render_mode cull_disabled, alpha_to_coverage;
// The sidewalk (scripts/world/ground.gd), cut away over the roadway: a stone curb, concrete flags
// laid square to the street, some newer, some cracked, with gum and stains on them, and further
// from any street the bare ground of the lots. The pieces laid on top (city_builder.gd's flats) use
// it too, marked by their vertex color: far greener than red is grass, far redder than blue the
// promenade's boards, anything else a concrete path.

#include "res://shaders/ground.gdshaderinc"
#include "res://shaders/glow.gdshaderinc"

uniform sampler2D concrete_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool has_concrete = false;
uniform bool pieces = false;
uniform float slab = 1.52;  // five feet

varying vec3 wpos;
varying vec3 kind;  // x: grass, y: boards

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	kind = vec3(step(0.3, COLOR.g - COLOR.r), step(0.3, COLOR.r - COLOR.b), 0.0);
}

void fragment() {
	vec2 p = wpos.xz;
	float fw = max(length(fwidth(p)) * 0.6, 0.0005);
	if (pieces && kind.x > 0.5) {
		// Mown grass: broad patches, and fine blades near by that blur away with distance.
		float near = 1.0 - smoothstep(0.02, 0.2, fw);
		float n = vnoise(p * 0.12) * 0.6 + vnoise(p * 0.9) * 0.4;
		vec3 c = mix(vec3(0.075, 0.085, 0.04), vec3(0.10, 0.115, 0.05), n);
		c = mix(c, vec3(0.12, 0.10, 0.07), smoothstep(0.6, 0.8, vnoise(p * 0.22 + 9.0)));  // worn through
		c *= 1.0 + (vnoise(p * vec2(23.0, 19.0)) - 0.5) * 0.7 * near;
		ALBEDO = c * mix(1.0, 0.7, wetness);
		ROUGHNESS = mix(0.95, 0.6, wetness);
		SPECULAR = 0.2;
	} else if (pieces && kind.y > 0.5) {
		// Weathered planks, 0.18 m wide.
		float at = (p.x + p.y * 0.35) / 0.18;
		float fine = 1.0 - smoothstep(0.1, 0.6, fwidth(at));
		float gap = (1.0 - step(0.08, fract(at))) * fine;
		vec3 c = mix(vec3(0.17, 0.135, 0.10), vec3(0.24, 0.20, 0.155), mix(0.5, hash(vec2(floor(at), 3.0)), fine));
		ALBEDO = c * (1.0 - 0.6 * gap) * mix(1.0, 0.6, wetness);
		ROUGHNESS = mix(0.9, 0.6, wetness);
		SPECULAR = 0.3;
	} else {
		float o = -to_curb(p);  // meters in from the curb
		if (pieces && o < 6.0) {
			discard;  // beside a street the flags are all there is
		}
		vec2 q = by_street(p);
		float big = vnoise(p * 0.07 + 11.0);
		float mid = vnoise(p * 0.6 + 3.0);
		float grain = 0.5;
		if (has_concrete) {
			grain = texture(concrete_tex, p / 2.9).g * 0.6 + texture(concrete_tex, p.yx / 7.3 + 0.21).g * 0.4;
		}
		// Every flag was poured on a day of its own.
		vec2 f = vec2(q.x, o) / slab;
		vec2 id = floor(f);
		vec2 to_edge = (0.5 - abs(fract(f) - 0.5)) * slab;
		float r = hash(id + 0.5);
		float seen = 1.0 - smoothstep(0.3, 1.1, fw);  // far off, all of them at once
		vec3 c = vec3(0.168, 0.162, 0.150) * (0.35 + 1.0 * grain) * mix(1.0, mix(0.8, 1.12, r), seen);
		c = mix(c, vec3(0.215, 0.213, 0.20) * (0.5 + 0.8 * grain), step(0.93, r) * seen);  // replaced last year
		c *= mix(0.72, 1.1, big) * mix(0.84, 1.08, mid);
		float joint = max(line_at(to_edge.x, 0.012, fw), line_at(to_edge.y, 0.012, fw));
		c *= 1.0 - 0.6 * joint;
		if (r < 0.16) {  // a cracked one
			float bend = (vnoise(q * 3.0) - 0.5) * 0.5 + (vnoise(q * 11.0) - 0.5) * 0.12;
			vec2 e = (fract(f) - 0.5) * slab;
			float across = dot(e, normalize(vec2(1.0, mix(-1.5, 1.5, hash(id + 8.0))))) + bend;
			c *= 1.0 - 0.6 * line_at(across, 0.008, fw);
		}
		// Old gum, trodden flat and black, and what has been spilled.
		vec2 g = p / 0.42;
		vec2 gid = floor(g);
		vec2 ge = (fract(g) - 0.5 - (vec2(hash(gid + 2.0), hash(gid + 6.0)) - 0.5) * 0.7) * 0.42;
		float spot = mix(0.012, 0.03, hash(gid + 9.0));
		float gum = clamp((spot - length(ge)) / fw + 0.5, 0.0, 1.0) * step(0.55, hash(gid)) * (1.0 - smoothstep(0.01, 0.04, fw));
		c *= 1.0 - 0.55 * gum;
		c *= 1.0 - 0.4 * smoothstep(0.66, 0.8, vnoise(p * 0.8 + 40.0));
		float rough = 0.9;
		// The curb: a hand's width of stone, worn light along its edge.
		float stone = clamp((0.17 - o) / fw + 0.5, 0.0, 1.0);
		vec3 cs = vec3(0.21, 0.203, 0.188) * mix(0.75, 1.1, vnoise(q * vec2(0.9, 3.0))) * (0.6 + 0.6 * grain);
		cs *= 1.0 - 0.5 * line_at(fract(q.x / 1.8) * 1.8 - 0.9, 0.01, fw);
		c = mix(c, cs, stone);
		c *= 1.0 - 0.45 * line_at(o - 0.18, 0.012, fw);
		// Lots and yards: dirt, rubble and old asphalt with weeds in it.
		float lot = pieces ? 0.0 : smoothstep(8.4, 9.0, o + (mid - 0.5) * 1.2);
		if (lot > 0.0) {
			float what = vnoise(p * 0.035 + 80.0);
			vec3 dirt = mix(vec3(0.13, 0.112, 0.088), vec3(0.115, 0.113, 0.108), smoothstep(0.4, 0.55, what)) * (0.35 + 1.1 * grain);
			dirt *= mix(0.7, 1.15, mid) * mix(0.8, 1.1, big);
			dirt = mix(dirt, vec3(0.06, 0.075, 0.03), smoothstep(0.62, 0.75, vnoise(p * 0.45 + 60.0) * 0.7 + vnoise(p * 3.1) * 0.3) * 0.8);
			// Bits of brick and concrete, in drifts: broken corners, no two alike.
			vec2 bid = floor(p / 0.3);
			float turn = hash(bid + 5.0) * 6.283;
			vec2 at = fract(p / 0.3) - 0.5 - (vec2(hash(bid + 1.0), hash(bid + 7.0)) - 0.5) * 0.4;
			at = mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * at;
			vec2 size = mix(vec2(0.07, 0.05), vec2(0.21, 0.12), vec2(hash(bid + 3.0), hash(bid + 4.0)));
			float edge = max(max(abs(at.x) / size.x, abs(at.y) / size.y), (at.x / size.x + at.y / size.y) * 0.72) + (vnoise(p * 55.0) - 0.5) * 0.55;
			float chip = step(1.0 - 0.22 * smoothstep(0.35, 0.75, vnoise(p * 0.5 + 31.0)), hash(bid)) * (1.0 - smoothstep(0.02, 0.07, fw)) * (1.0 - smoothstep(0.85, 1.0, edge));
			vec3 bit = mix(vec3(0.150, 0.144, 0.134), vec3(0.140, 0.082, 0.062), step(0.62, hash(bid + 9.0))) * mix(0.6, 1.1, hash(bid + 3.0)) * (0.55 + 0.7 * grain);
			dirt = mix(dirt, bit, chip * 0.9);
			c = mix(c, dirt, lot);
		}
		// Wet concrete darkens a little less than asphalt and stays duller.
		float damp = smoothstep(0.6, 0.75, vnoise(p * 0.23 + 21.0)) * 0.35;
		float wet = max(wetness, damp);
		c *= mix(1.0, mix(0.44, 0.60, glow_on), wet);
		ALBEDO = c;
		ROUGHNESS = mix(rough, 0.38, wet);
		SPECULAR = mix(0.35, 0.6, wet);
		if (!pieces) {
			// How much of the pixel it covers, as that share of its samples. The engine makes the
			// share out of (ALPHA - 0.5) / fwidth(ALPHA) + 0.5, 0.5 being the threshold and the edge
			// together, so ALPHA is the way to the curb and not a share itself: one that is 1 all
			// over the sidewalk came out as a half near the camera, and the road showed through.
			ALPHA = 0.5 + o * 0.25;
			ALPHA_SCISSOR_THRESHOLD = 0.1;
			ALPHA_ANTIALIASING_EDGE = 0.4;
			ALPHA_TEXTURE_COORDINATE = p * 0.01;  // the engine thickens what is far off in this; nothing here
		}
	}
	EMISSION = ALBEDO * street_glow(p) * mix(1.0, 1.4, wetness);
}
