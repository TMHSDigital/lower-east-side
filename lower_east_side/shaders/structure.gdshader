shader_type spatial;
// The bridges, the raised FDR Drive, the footbridges and the river's walls (scripts/world/waterfront.gd):
// riveted steel under old paint, blocks of stone, stained concrete and worn asphalt. Nothing here has
// pictures of its own but for the grain of the concrete and the graffiti the houses have too.
//
// UV: meters along a face, and down from its top. UV2: meters from its top to its bottom, and how long
// the whole thing is; below 0 where the meters along run from right to left as you look at it.

#include "res://shaders/glow.gdshaderinc"

uniform sampler2D grain_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D graffiti_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float wetness = 0.0;
uniform float raining = 0.0;

const float GRAIN = 0.225;  // how bright the grain is on average. It is gray, which Godot never converts
const vec3 RUST = vec3(0.105, 0.043, 0.020);

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * 0.1031);
	q += dot(q, q.yzx + 33.33);
	return fract((q.x + q.y) * q.z);
}

float grain(vec2 at) {
	return pow(clamp(texture(grain_tex, at).r, 0.0, 1.0), 2.2) / GRAIN;
}

// 1 on a line `half_w` wide either side of 0, no thinner than what a pixel shows, and as much fainter.
float line_at(float d, float half_w, float px) {
	float w = max(half_w, px * 0.7);
	return (1.0 - smoothstep(w - px * 0.5, w + px * 0.5, abs(d))) * half_w / w;
}

// A row of rivets: x light from above, y the shade under them. `along` it and `off` it in meters.
vec2 rivets(float along, float off, float px) {
	vec2 d = vec2((fract(along / 0.16) - 0.5) * 0.16, off);
	float there = (1.0 - smoothstep(0.024, 0.024 + max(px, 0.006), length(d))) * (1.0 - smoothstep(0.012, 0.045, px));
	float under = (1.0 - smoothstep(0.026, 0.040 + px, length(d - vec2(0.0, 0.014)))) * (1.0 - smoothstep(0.012, 0.045, px));
	return vec2(there, max(under - there, 0.0));
}

vec4 spray(float n, vec2 at) {
	if (at.x < 0.01 || at.y < 0.01 || at.x > 0.99 || at.y > 0.99) {
		return vec4(0.0);
	}
	return texture(graffiti_tex, (vec2(mod(n, 4.0), floor(n / 4.0)) + at) / 4.0);
}

void fragment() {
	int kind = int(COLOR.a * 5.0 + 0.5);  // waterfront.gd: 5 as it is, 4 steel, 3 stone, 2 concrete, 1 road
	vec3 n = normalize(wnrm);
	vec3 paint = pow(clamp(COLOR.rgb, 0.0, 1.0), vec3(2.2));
	vec3 c = paint;
	bool flat_on = abs(n.y) > 0.6;
	float u = UV.x;
	float down = UV.y;
	float tall = UV2.x;
	float whole = abs(UV2.y);
	vec2 at = flat_on ? wpos.xz : vec2(dot(wpos.xz, normalize(vec2(-n.z, n.x) + 1e-5)), wpos.y);
	float px = max(length(fwidth(at)), 1e-4);
	float fine = grain(at * 0.45);
	float big = grain(at * vec2(0.043, 0.051) + 0.37);
	float runs = grain(vec2(at.x * 0.31, at.y * 0.021 + 0.13));  // what the rain has drawn down it
	float rough = 0.9;

	if (kind == 4) {
		float plate = 3.0;
		float x = (fract(u / plate) - 0.5) * plate;  // 0 at a seam
		float own = hash(vec2(floor(u / plate + 0.5), floor(whole)));
		c = mix(vec3(dot(c, vec3(0.3, 0.6, 0.1))), c, 0.48) * (0.82 + 0.22 * own) * (0.86 + 0.14 * fine);
		c = mix(c, vec3(0.30, 0.31, 0.30), clamp(big - 0.95, 0.0, 1.0) * 0.45);  // chalky where the sun bleached it
		vec2 dots = vec2(0.0);
		float near_edge = 9.0;
		if (tall > 0.25) {
			dots = max(rivets(u, down - 0.09, px), rivets(u, tall - down - 0.09, px));
			near_edge = min(down, tall - down);
		}
		if (tall > 0.8 && !flat_on) {
			dots = max(dots, max(rivets(down, x - 0.10, px).xy, rivets(down, x + 0.10, px).xy));
			c *= 1.0 - 0.55 * line_at(x, 0.008, px);
			c *= 1.0 - 0.35 * line_at(abs(x) - 0.17, 0.006, px);
			c *= 1.0 - 0.45 * (line_at(down - 0.18, 0.006, px) + line_at(tall - down - 0.18, 0.006, px));
			near_edge = min(near_edge, abs(x) + 0.05);
		}
		// Rust: at the seams and the lower edge, where water stands, and in runs from there.
		float patchy = grain(at * 0.17 + 0.61) * 0.6 + big * 0.5 + fine * 0.22;
		float at_edge = exp(-near_edge * 5.0) * 0.36 + exp(-max(tall - down, 0.0) * 2.4) * 0.2 * float(!flat_on);
		float rust = smoothstep(1.86, 2.45, patchy + at_edge + (flat_on ? 0.10 : 0.0));
		rust = max(rust, 0.7 * smoothstep(1.6, 2.1, runs + at_edge * 0.6) * float(!flat_on));
		c = mix(c, RUST * (0.75 + 0.45 * fine), rust * 0.8);
		c *= mix(1.0, 0.62, smoothstep(1.05, 1.8, runs * 0.5 + big * 0.5));
		c *= 1.0 + dots.x * 0.42;
		c *= 1.0 - dots.y * 0.6;
		rough = mix(0.62, 0.95, rust);
	} else if (kind == 3) {
		float row = floor(wpos.y / 0.62);
		float wide = 1.35;
		float x = u / wide + 0.5 * mod(row, 2.0) + 0.24 * hash(vec2(row, 3.0));
		float block = hash(vec2(floor(x), row + floor(whole)));
		vec2 in_it = vec2((0.5 - abs(fract(x) - 0.5)) * wide, fract(wpos.y / 0.62) * 0.62);
		if (flat_on) {
			in_it = vec2(0.3);
			block = 0.5;
		}
		float joint = max(line_at(in_it.x, 0.016, px), max(line_at(in_it.y, 0.014, px), line_at(0.62 - in_it.y, 0.006, px)));
		c *= (0.68 + 0.46 * block) * (0.72 + 0.28 * fine) * mix(vec3(1.0), vec3(1.10, 1.0, 0.86), hash(vec2(block * 91.0, 2.0)));
		c *= 1.0 + 0.20 * line_at(0.59 - in_it.y, 0.03, px) - 0.20 * line_at(in_it.y - 0.05, 0.035, px);  // rough faces, lit from above
		c = mix(c, vec3(0.060, 0.054, 0.048), joint * 0.8);
		c *= mix(1.0, 0.5, smoothstep(1.1, 2.1, runs * 0.6 + big * 0.5) * 0.9);
		c *= mix(0.60, 1.0, smoothstep(0.0, 1.3, wpos.y + 0.5 * big));
		c = mix(c, vec3(0.40, 0.39, 0.36), smoothstep(1.8, 2.6, runs) * 0.22);  // lime from the joints
	} else if (kind == 2) {
		c *= (0.72 + 0.28 * fine) * (0.76 + 0.20 * big);
		if (!flat_on && tall > 0.7) {
			c *= 1.0 - 0.30 * line_at((fract(u / 2.4) - 0.5) * 2.4, 0.007, px) - 0.22 * line_at((fract(wpos.y / 1.2) - 0.5) * 1.2, 0.006, px);
		}
		c *= mix(1.0, 0.52, smoothstep(1.2, 2.4, runs + 0.4 * exp(-down * 1.2)) * float(!flat_on));
		float gone = smoothstep(2.05, 2.12, grain(at * 0.11 + 0.23) * 0.7 + big * 0.45 + fine * 0.10);  // spalled off its iron
		float iron = line_at((fract(at.x / 0.3) - 0.5) * 0.3, 0.012, px) * gone;
		c = mix(c, paint * 0.42 * (0.5 + 0.5 * fine), gone);
		c = mix(c, RUST, max(iron * 0.9, 0.45 * smoothstep(1.9, 2.8, runs * 0.7 + big * 0.5)));
	} else if (kind == 1) {
		c = vec3(0.052, 0.052, 0.055) * (0.55 + 0.45 * fine) * (0.75 + 0.35 * big);
		float lane = (fract(down / 3.5) - 0.5) * 3.5;
		float dashes = line_at(lane, 0.06, px) * step(fract(u / 12.0), 0.3) * step(2.0, min(down, tall - down));
		c = mix(c, vec3(0.42), dashes * 0.55 * smoothstep(0.3, 0.8, fine));
	}

	// What has been sprayed on it, as high as an arm reaches.
	if ((kind == 3 || kind == 2) && abs(n.y) < 0.3 && wpos.y < 3.4 && wpos.y > 0.1 && tall > 1.0) {
		float right = UV2.y < 0.0 ? whole - u : u;
		vec4 g = vec4(0.0);
		if (whole > 5.0) {
			float cell = floor(right / 6.0);
			if ((cell + 1.0) * 6.0 < whole) {
				float r = hash(vec2(cell, floor(whole)));
				float in_cell = right - cell * 6.0;
				if (r < 0.42) {
					g = spray(floor(r / 0.42 * 8.0), vec2((in_cell - 1.2) / 3.5, (3.15 - wpos.y) / 3.5));
				} else if (r < 0.9) {
					g = spray(8.0 + floor((r - 0.42) / 0.48 * 8.0), vec2((in_cell - 1.0 - r) / 2.4, (2.5 - wpos.y) / 2.4));
				}
			}
		} else if (whole > 1.2) {
			float r = hash(floor(wpos.xz / 2.0) + n.xz * 3.0);
			g = r < 0.7 ? spray(8.0 + floor(r / 0.7 * 8.0), vec2((right - whole * 0.5) / 1.5 + 0.5, (2.2 - wpos.y) / 1.5)) : vec4(0.0);
		}
		c = mix(c, g.rgb * (0.55 + 0.45 * fine), g.a * 0.9 * smoothstep(0.12, 0.35, fine));
	}

	// Dry and dark under the deck, where a hundred years of soot stays.
	float under = smoothstep(-0.35, -0.8, n.y);
	c *= mix(1.0, 0.34, under);
	float wet = wetness * (1.0 - under) * (n.y > 0.5 ? 1.0 : mix(0.55, 1.0, smoothstep(0.7, 1.25, runs)));
	c *= mix(1.0, 0.55, wet);
	rough = mix(rough, n.y > 0.5 ? 0.22 : 0.42, wet);

	ALBEDO = c;
	ROUGHNESS = rough;
	SPECULAR = mix(0.35, 0.5, wet);
	AO = mix(1.0, 0.35, under);
	EMISSION = c * street_glow(wpos.xz + n.xz * 1.6) * 0.8 / (1.0 + pow(max(wpos.y - 2.0, 0.0) / 3.2, 2.0));
}
