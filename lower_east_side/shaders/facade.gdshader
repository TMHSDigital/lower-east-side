shader_type spatial;
render_mode cull_disabled;
// Tenement facades: brick in many colors with a century of soot on it, whole windows fitted to
// each wall, cornices, storefronts with rooms behind the glass, roll-down gates and graffiti.
// city_builder.gd gives every wall its measures: UV = (meters along the wall, its length),
// UV2 = (the building's height, a number of its own from 0 to 1). The storefronts go by a grid of
// 6 m along the world's axes instead, which signs.gd and graffiti.gd share.

uniform sampler2D brick_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_nrm : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D graffiti_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_brick = false;
uniform bool has_brick_nrm = false;
uniform bool has_graffiti = false;
uniform float brick_tile = 1.6;      // metres per texture repeat
uniform float floor_h = 3.3;
uniform float night = 0.0;  // 0 by day, 1 at night (day_night.gd): lights some upper windows

#include "res://shaders/glow.gdshaderinc"

varying vec3 wpos;
varying vec3 wnrm;
varying flat vec4 wall_of;  // wall length, height, seed

// Hash without sin(): the sin() version loses precision on GPUs and turns tiny
// interpolation wobble into per-pixel noise (the "TV static" on facades).
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// 1 between a and b, 0 outside, with an edge as wide as a pixel (`fw`).
float span(float x, float a, float b, float fw) {
	return clamp((x - a) / fw + 0.5, 0.0, 1.0) * clamp((b - x) / fw + 0.5, 0.0, 1.0);
}
// What each storefront sells (signs.gd, kinds_map): one texel to KIND_CELL metres from kinds_from.
uniform sampler2D shop_kinds : hint_default_black, filter_nearest, repeat_disable;
uniform vec2 kinds_from = vec2(0.0);
const float KIND_CELL = 2.0;
uniform vec2 open_shops[5];  // where main.gd put doors to shops (catalog/shops.gd)
vec3 to_lin(vec3 c) { return pow(c, vec3(2.2)); }

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	wall_of = vec4(UV.y, UV2.x, UV2.y, 0.0);
}

// The picture in cell `n` (0 to 7 big pieces, 8 to 15 tags) at `at`, 0 to 1 over the cell.
vec4 spray(float n, vec2 at) {
	if (at.x < 0.01 || at.y < 0.01 || at.x > 0.99 || at.y > 0.99) {
		return vec4(0.0);
	}
	at.x = 1.0 - at.x;  // a wall's meters run from right to left, seen from the street
	vec2 cell = vec2(mod(n, 4.0), floor(n / 4.0));
	return texture(graffiti_tex, (cell + at) / 4.0);
}

// Shop interiors (#65): each lit shopfront is a box room behind the glass, traced per
// pixel from the camera ray ("interior mapping"), so the shelves, ceiling lights and
// floor move with parallax instead of being painted flat on the pane.

// Shelving on a wall: boards every 0.46 m up to about 2 m, stocked with packages of
// varied width, height and colour per shop. a: metres along the wall, y: height.
vec3 shop_shelves(float a, float y, float cell, float shop, float seed, vec3 room) {
	if (y < 0.25 || y > 2.09) {
		return room;
	}
	float row = floor((y - 0.25) / 0.46);
	float ry = fract((y - 0.25) / 0.46);
	vec3 c = room * 0.8;
	float w = mix(0.1, 0.24, fract(shop * 13.0));
	vec2 id = vec2(floor(a / w), row + cell * 7.0);
	float gh = hash(id + seed * 5.0);
	float gw = fract(a / w);
	float top = 0.08 + mix(0.35, 0.82, hash(id + seed * 11.0));
	float gk = hash(floor(vec2(a / w / 3.0, id.y)) + seed * 7.0);  // the same thing stands three wide
	vec3 goods = 0.5 + 0.5 * cos(6.2831 * (gk + 0.3 * shop + vec3(0.0, 0.33, 0.67)));
	goods = to_lin(mix(vec3(0.5), goods, 0.42) * (0.34 + 0.3 * fract(gk * 9.0)));  // colours picked in sRGB
	goods = mix(goods, vec3(0.3, 0.28, 0.23), step(0.72, fract(gk * 5.0)) * 0.8);
	goods = mix(goods, mix(vec3(0.3, 0.27, 0.2), goods.zxy, step(0.5, fract(gk * 3.0))), step(top * 0.35, ry) * step(ry, top * 0.6) * 0.75);  // a label
	goods *= 0.75 + 0.25 * smoothstep(top - 0.1, top, ry);  // lit tops
	float item = step(0.16, gh) * step(0.07, gw) * step(gw, 0.93) * step(0.07, ry) * step(ry, top);
	c = mix(c, goods, item);
	c = mix(c, vec3(0.07, 0.055, 0.04), step(ry, 0.06));  // the shelf board
	return c;
}

float box2(float x, float a, float b) {
	return step(a, x) * step(x, b);
}

// Clothes on a rail under a shelf of boxes: a tailor, a dry cleaner, secondhand things.
vec3 shop_rail(float a, float y, float cell, float seed, vec3 room) {
	vec3 c = room * 0.85;
	float n = floor(a / 0.13);
	float x = fract(a / 0.13);
	float h = hash(vec2(n, cell + seed * 7.0));
	float h2 = hash(vec2(n + 31.0, cell + seed * 3.0));
	vec3 cloth = h2 < 0.3 ? vec3(0.035, 0.04, 0.055) : h2 < 0.5 ? vec3(0.17, 0.15, 0.12) : h2 < 0.65 ? vec3(0.10, 0.025, 0.03)
		: h2 < 0.8 ? vec3(0.05, 0.075, 0.12) : h2 < 0.9 ? vec3(0.06, 0.08, 0.05) : vec3(0.27, 0.26, 0.23);
	float hem = mix(0.5, 1.05, h);
	float worn = box2(y, hem, 1.66) * step(abs(x - 0.5), 0.47 - 0.3 * smoothstep(1.56, 1.66, y));
	c = mix(c, cloth * (0.55 + 0.6 * sin(3.14159 * x)), worn);
	c = mix(c, vec3(0.22), box2(y, 1.675, 1.7));
	float b = floor(a / 0.5);
	float bh = hash(vec2(b, cell + 5.0));
	c = mix(c, vec3(0.20, 0.15, 0.10) * (0.6 + 0.6 * bh), box2(y, 1.9, 1.98 + 0.2 * bh) * box2(fract(a / 0.5), 0.05, 0.9));
	return mix(c, vec3(0.06, 0.045, 0.03), box2(y, 1.86, 1.9));
}

// A kitchen: steel counter, white tiles, and the menu lit up over it.
vec3 shop_kitchen(float a, float y, float cell, float seed) {
	if (y < 1.02) {
		return vec3(0.16, 0.165, 0.17) * (0.55 + 0.45 * y) * (1.0 - 0.5 * step(fract(a / 0.9), 0.02)) + 0.2 * box2(y, 0.97, 1.02);
	}
	vec2 tile = vec2(fract(a / 0.15), fract(y / 0.15));
	vec3 c = vec3(0.26, 0.255, 0.23) * (0.7 + 0.3 * step(0.07, tile.x) * step(0.07, tile.y));
	float pan = fract(a / 0.7);
	c = mix(c, vec3(0.09, 0.09, 0.095), step(length(vec2((pan - 0.5) * 0.7, y - 1.02) * vec2(1.0, 1.3)), 0.2) * step(0.35, hash(vec2(floor(a / 0.7), cell))));
	if (y > 1.55 && y < 2.12) {
		float n = floor(a / 1.1);
		float x = fract(a / 1.1);
		float r = hash(vec2(n, cell + seed * 9.0));
		vec3 board = r < 0.35 ? vec3(0.55, 0.07, 0.04) : r < 0.7 ? vec3(0.75, 0.62, 0.36) : vec3(0.05, 0.12, 0.09);
		vec3 ink = r < 0.35 || r >= 0.7 ? vec3(0.9, 0.8, 0.5) : vec3(0.12, 0.03, 0.02);
		float row = fract((y - 1.55) / 0.095);
		float word = step(0.25, hash(vec2(floor(x * 22.0), floor((y - 1.55) / 0.095) + n * 9.0)));
		board = mix(board, ink, box2(row, 0.3, 0.65) * box2(x, 0.4, 0.92) * word * box2(y, 1.6, 2.06));
		float dish = length(vec2((x - 0.2) * 1.1, y - 1.83));
		board = mix(board, mix(vec3(0.45, 0.17, 0.04), vec3(0.7, 0.68, 0.6), step(0.1, dish)), step(dish, 0.14));
		c = mix(vec3(0.02), board * 1.5, box2(x, 0.03, 0.97) * box2(y, 1.58, 2.09));
	}
	return c;
}

// Two rows of washers, each with a round door.
vec3 shop_washers(float a, float y, float cell, vec3 room) {
	if (y > 1.95) {
		return room;
	}
	vec2 p = vec2(fract(a / 0.72) * 0.72 - 0.36, mod(y, 0.975) - 0.42);
	float r = length(p);
	vec3 c = vec3(0.33, 0.33, 0.31) * step(abs(p.x), 0.345) * step(p.y, 0.53);
	c = mix(c, vec3(0.09, 0.12, 0.2), step(abs(p.x), 0.31) * box2(p.y, 0.36, 0.49));
	c = mix(c, vec3(0.5, 0.1, 0.05), step(length(p - vec2(0.22, 0.425)), 0.025));
	c = mix(c, vec3(0.45), step(r, 0.27));
	vec3 wash = mix(vec3(0.02, 0.03, 0.04), vec3(0.1, 0.12, 0.16), step(p.y, -0.05) * step(0.4, hash(vec2(floor(a / 0.72), floor(y / 0.975) + cell))));
	return mix(c, wash, step(r, 0.215));
}

// Mirrors with a light over each, and the chairs before them.
vec3 shop_mirrors(float a, float y, float cell, float shop, vec3 room) {
	float x = fract(a / 1.35) * 1.35 - 0.675;
	vec3 c = y < 1.0 ? room * 0.55 : vec3(0.24, 0.23, 0.2);
	c = mix(c, vec3(0.05), step(abs(x), 0.44) * box2(y, 0.98, 1.92));
	c = mix(c, mix(vec3(0.09, 0.11, 0.12), vec3(0.3, 0.33, 0.33), smoothstep(-0.4, 0.4, x + (y - 1.45) * 0.8)), step(abs(x), 0.4) * box2(y, 1.02, 1.88));
	c = mix(c, vec3(1.7, 1.6, 1.35), step(abs(x), 0.3) * box2(y, 1.97, 2.03));
	c = mix(c, vec3(0.1, 0.06, 0.04), step(abs(x), 0.55) * box2(y, 0.86, 0.92));
	float jar = hash(vec2(floor(a / 0.09), cell));
	c = mix(c, mix(vec3(0.05, 0.15, 0.3), vec3(0.4, 0.35, 0.3), jar), step(abs(x), 0.5) * box2(y, 0.92, 0.97 + 0.1 * jar) * step(0.45, jar));
	vec3 seat = shop < 0.4 ? vec3(0.16, 0.015, 0.015) : shop < 0.7 ? vec3(0.02, 0.02, 0.022) : vec3(0.02, 0.07, 0.06);
	float chair = max(step(abs(x), 0.25) * box2(y, 0.5, 1.2), step(abs(x), 0.33) * box2(y, 0.45, 0.62));
	c = mix(c, seat * (0.6 + 0.6 * smoothstep(0.3, -0.3, x)), chair);
	return mix(c, vec3(0.3), step(abs(x), 0.05) * box2(y, 0.12, 0.45) + step(abs(x), 0.24) * box2(y, 0.08, 0.13));
}

// Pictures and notices in frames over a glass case: travel, tattoos, checks cashed, spectacles.
vec3 shop_pictures(float a, float y, float cell, float seed, vec3 room) {
	if (y < 1.0) {
		float thing = hash(vec2(floor(a / 0.11), cell + 3.0));
		vec3 c = mix(vec3(0.05, 0.035, 0.025), vec3(0.2, 0.2, 0.18), step(0.55, y));
		c = mix(c, 0.35 * vec3(thing, 0.6 * fract(thing * 7.0), fract(thing * 3.0)), box2(fract(a / 0.11), 0.2, 0.8) * box2(y, 0.62, 0.66 + 0.1 * thing) * step(0.3, thing));
		return mix(c, vec3(0.42), box2(y, 0.95, 1.0));
	}
	vec2 id = vec2(floor(a / 0.62), floor((y - 1.08) / 0.52));
	vec2 p = vec2(fract(a / 0.62), fract((y - 1.08) / 0.52));
	float h = hash(id + cell + seed * 5.0);
	float h2 = hash(id + cell + 17.0);
	if (y < 1.08 || y > 2.12 || h < 0.12 || abs(p.x - 0.5) > 0.42 || abs(p.y - 0.5) > 0.42) {
		return room * 0.9;
	}
	vec3 low = 0.4 * (0.5 + 0.5 * cos(6.2831 * (h + vec3(0.0, 0.33, 0.67))));
	vec3 high = 0.5 * (0.6 + 0.4 * cos(6.2831 * (h2 + vec3(0.1, 0.25, 0.45))));
	vec3 pic = mix(mix(low, vec3(0.1), 0.35), high, smoothstep(0.4, 0.45, p.y + 0.15 * sin(p.x * 7.0 + h * 20.0)));
	pic = mix(pic, vec3(0.5, 0.48, 0.42), step(abs(p.x - 0.5), 0.3) * box2(p.y, 0.14, 0.22));
	return abs(p.x - 0.5) > 0.38 || abs(p.y - 0.5) > 0.37 ? vec3(0.03) : pic;
}

// Record sleeves on the wall over bins full of more.
vec3 shop_records(float a, float y, float cell, vec3 room) {
	if (y < 0.95) {
		float n = floor(a / 0.05);
		float h = hash(vec2(n, cell));
		vec3 c = vec3(0.07, 0.045, 0.03) * (0.7 + 0.3 * step(0.03, fract(a / 1.2)));
		vec3 card = 0.4 * (0.5 + 0.5 * cos(6.2831 * (h + vec3(0.0, 0.33, 0.67))));
		return mix(c, mix(card, vec3(0.2), 0.4), box2(y, 0.72, 0.82 + 0.1 * h));
	}
	vec2 id = vec2(floor(a / 0.38), floor((y - 1.0) / 0.38));
	vec2 p = vec2(fract(a / 0.38), fract((y - 1.0) / 0.38)) - 0.5;
	if (y < 1.0 || y > 2.14 || abs(p.x) > 0.42 || abs(p.y) > 0.42) {
		return room * 0.7;
	}
	float h = hash(id + cell);
	float h2 = hash(id + cell + 9.0);
	vec3 one = mix(vec3(0.12), 0.32 * (0.5 + 0.5 * cos(6.2831 * (h + vec3(0.0, 0.33, 0.67)))), 0.45);
	vec3 two = mix(vec3(0.03), vec3(0.5, 0.46, 0.38), h2);
	float in_it = h2 < 0.35 ? step(length(p), 0.27) : h2 < 0.65 ? step(p.x + p.y * (h - 0.5) * 3.0, 0.0) : step(p.y, -0.2);
	return mix(one, two, in_it);
}

// Sofas and standing lamps, a picture over each.
vec3 shop_sofas(float a, float y, float cell, float seed, vec3 room) {
	float n = floor(a / 2.4);
	float x = fract(a / 2.4) * 2.4 - 1.05;
	float h = hash(vec2(n, cell + seed * 3.0));
	vec3 cloth = h < 0.3 ? vec3(0.13, 0.03, 0.03) : h < 0.55 ? vec3(0.17, 0.13, 0.07) : h < 0.8 ? vec3(0.04, 0.08, 0.07) : vec3(0.05, 0.06, 0.1);
	vec3 c = room * 0.9;
	c = mix(c, 0.3 * vec3(0.5 + 0.5 * h, 0.45, 1.0 - 0.6 * h), step(abs(x), 0.45) * box2(y, 1.3, 1.85));
	c = mix(c, vec3(0.03), step(abs(x), 0.5) * box2(y, 1.25, 1.9) * (1.0 - step(abs(x), 0.45) * box2(y, 1.3, 1.85)));
	float seams = 0.7 + 0.3 * smoothstep(0.0, 0.05, abs(fract((x + 0.85) / 0.57) - 0.5) * 0.57);
	c = mix(c, cloth * 0.75 * seams, step(abs(x), 0.85) * box2(y, 0.4, 0.98));
	c = mix(c, cloth * 1.25, step(abs(x), 0.88) * box2(y, 0.38, 0.55));
	c = mix(c, cloth, step(abs(abs(x) - 0.9), 0.1) * box2(y, 0.12, 0.72) + step(abs(x), 0.9) * box2(y, 0.12, 0.38));
	float lamp = x - 1.18;
	c = mix(c, vec3(0.05), step(abs(lamp), 0.012) * box2(y, 0.1, 1.4));
	return mix(c, vec3(1.5, 1.15, 0.65), step(abs(lamp), 0.2 - 0.25 * (y - 1.4)) * box2(y, 1.4, 1.75));
}

// Shelves again, with one sort of thing on them: bottles, loaves, shoes, or tools on hooks.
vec3 shop_things(int kind, float a, float y, float cell, float seed, vec3 room) {
	float tall = kind == 2 ? 0.37 : 0.42;
	float wide = kind == 2 ? 0.095 : kind == 10 ? 0.25 : kind == 11 ? 0.21 : 0.3;
	vec2 id = vec2(floor(a / wide), floor((y - 0.25) / tall));
	vec2 p = vec2(fract(a / wide) - 0.5, fract((y - 0.25) / tall));
	float h = hash(id + cell * 7.0 + seed * 5.0);
	float h2 = hash(id + cell * 3.0 + 11.0);
	vec3 c = kind == 11 ? vec3(0.17, 0.12, 0.07) : kind == 10 ? vec3(0.25, 0.22, 0.17) : room * 0.85;
	if (y < 0.25 || y > 0.25 + tall * (kind == 2 ? 5.0 : 4.0)) {
		return room * 0.8;
	}
	float it = 0.0;
	vec3 col = vec3(0.1);
	if (kind == 2) {  // shoulders, a neck, a label
		float w = p.y < 0.5 ? 0.4 : mix(0.4, 0.13, smoothstep(0.5, 0.6, p.y));
		it = step(abs(p.x), w) * box2(p.y, 0.07, 0.72 + 0.15 * h2) * step(0.08, h);
		col = h < 0.35 ? vec3(0.02, 0.07, 0.03) : h < 0.6 ? vec3(0.17, 0.075, 0.015) : h < 0.8 ? vec3(0.22, 0.24, 0.24) : vec3(0.09, 0.012, 0.015);
		col *= 0.7 + 1.4 * smoothstep(0.12, 0.0, abs(p.x + 0.17));
		col = mix(col, h2 < 0.5 ? vec3(0.4, 0.37, 0.28) : vec3(0.3, 0.05, 0.04), box2(p.y, 0.18, 0.42) * step(abs(p.x), 0.4));
	} else if (kind == 10) {  // loaves, round or long
		float r = length(vec2(p.x * 1.05, (p.y - 0.07) * mix(1.2, 1.9, h2)));
		it = step(r, 0.47) * step(0.07, p.y) * step(0.1, h);
		col = mix(vec3(0.3, 0.14, 0.04), vec3(0.42, 0.27, 0.11), h) * (1.15 - r) * (1.0 - 0.4 * step(abs(fract(p.x * 4.0 + p.y * 2.0) - 0.5), 0.06));
	} else if (kind == 11) {  // a handle and a head
		vec2 q = vec2(p.x * 0.21, p.y * 0.42);
		float len = mix(0.2, 0.33, h);
		it = step(abs(q.x), 0.014) * box2(q.y, 0.37 - len, 0.37);
		col = h2 < 0.4 ? vec3(0.32, 0.04, 0.02) : h2 < 0.7 ? vec3(0.25, 0.16, 0.07) : vec3(0.35, 0.25, 0.02);
		float head = h < 0.4 ? step(abs(q.x + 0.015), 0.055) * box2(q.y, 0.32, 0.365) : h < 0.7 ? step(length(q - vec2(0.0, 0.33)), 0.04) : step(abs(q.x), 0.05) * box2(q.y, 0.2, 0.36);
		col = mix(col, vec3(0.2, 0.21, 0.22), head);
		it = max(it, head) * step(0.1, h);
	} else {  // shoes in pairs
		float x = fract(p.x * 2.0 + 1.0) - 0.5;
		it = max(step(abs(x), 0.42) * box2(p.y, 0.07, 0.24 - 0.12 * x), box2(x, -0.42, -0.08) * box2(p.y, 0.07, 0.24 + 0.22 * h2)) * step(0.12, h);
		col = h < 0.45 ? vec3(0.025) : h < 0.7 ? vec3(0.13, 0.06, 0.03) : h < 0.85 ? vec3(0.3, 0.29, 0.26) : vec3(0.2, 0.03, 0.03);
	}
	c = mix(c, col, it);
	return kind == 11 ? c : mix(c, vec3(0.07, 0.055, 0.04), step(p.y, 0.07));
}

// A wall of the shop, by what it sells (signs.gd, KINDS).
vec3 shop_wall(int kind, float a, float y, float cell, float shop, float seed, vec3 room) {
	if (kind == 3) {
		return shop_rail(a, y, cell, seed, room);
	} else if (kind == 4) {
		return shop_kitchen(a, y, cell, seed);
	} else if (kind == 5) {
		return shop_washers(a, y, cell, room);
	} else if (kind == 6) {
		return shop_mirrors(a, y, cell, shop, room);
	} else if (kind == 7) {
		return shop_pictures(a, y, cell, seed, room);
	} else if (kind == 8) {
		return shop_records(a, y, cell, room);
	} else if (kind == 9) {
		return shop_sofas(a, y, cell, seed, room);
	} else if (kind == 2 || kind >= 10) {
		return shop_things(kind, a, y, cell, seed, room);
	}
	return shop_shelves(a, y, cell, shop, seed, room);
}

// The colour seen through the glass at wall point (u, v) along world ray d.
vec3 shop_interior(int kind, float u, float v, vec3 dw, vec2 t, vec2 n2, float seed, float fh) {
	float cell = floor(u / 6.0);
	float shop = hash(vec2(cell, seed + 21.0));
	float x0 = 0.45;
	float x1 = 5.91;
	float y0 = 0.125 * fh;
	float y1 = 0.695 * fh;
	float depth = mix(3.5, 6.5, hash(vec2(cell, seed + 3.0)));
	vec3 d = vec3(dot(dw.xz, t), dw.y, -dot(dw.xz, n2));
	d.z = max(d.z, 0.02);
	vec3 p = vec3(fract(u / 6.0) * 6.0, v, 0.0);
	float sb = depth / d.z;
	float sx = abs(d.x) < 1e-4 ? 1e6 : ((d.x > 0.0 ? x1 : x0) - p.x) / d.x;
	float sy = abs(d.y) < 1e-4 ? 1e6 : ((d.y > 0.0 ? y1 : y0) - p.y) / d.y;
	float s = min(sb, min(sx, sy));
	vec3 h = p + d * s;
	vec3 room = to_lin(vec3(0.3, 0.27, 0.24) + 0.1 * vec3(shop, fract(shop * 3.0), fract(shop * 5.0)));
	vec3 c;
	if (s == sy && d.y > 0.0) {
		// Ceiling: rows of fluorescent tubes across the room.
		float tube = step(abs(fract(h.z / 1.7) - 0.5), 0.05) * step(0.9, h.x) * step(h.x, 5.4);
		c = mix(room * 0.7, vec3(2.0, 1.9, 1.65), tube);
	} else if (s == sy) {
		// Floor tiles.
		float chk = mod(floor(h.x / 0.4) + floor(h.z / 0.4), 2.0);
		c = mix(vec3(0.016, 0.015, 0.014), vec3(0.03, 0.029, 0.026), chk);
	} else if (s == sb) {
		c = shop_wall(kind, h.x, h.y, cell, shop, seed, room);
	} else {
		c = shop_wall(kind, h.z + (d.x > 0.0 ? 20.0 : 40.0), h.y, cell, shop, seed, room) * 0.75;
	}
	// A counter just inside the glass, up to hip height, on the left of the shop.
	float sc = 0.7 / d.z;
	vec3 hc = p + d * sc;
	if (sc < s && hc.y < 1.0 && hc.x > 1.0 && hc.x < 3.2) {
		c = vec3(0.04, 0.022, 0.012) * (0.7 + 0.3 * step(0.95, hc.y));
	}
	// Light: dimmer low down, and toward the sides of the room.
	c *= mix(0.6, 1.0, smoothstep(y0, y1, h.y));
	return c;
}

// How much of a strip light a shop has over its sign.
float shut_light(float id, float seed, float shut) {
	return step(0.35, hash(vec2(id, seed + 41.0))) * mix(1.0, 0.35, shut);
}

// What the walls are made of. Linear colors.
vec3 brick_color(float n) {
	if (n < 0.24) { return vec3(0.185, 0.066, 0.044); }  // red
	if (n < 0.40) { return vec3(0.110, 0.043, 0.032); }  // oxblood
	if (n < 0.54) { return vec3(0.095, 0.060, 0.042); }  // brown
	if (n < 0.66) { return vec3(0.245, 0.175, 0.105); }  // buff
	if (n < 0.76) { return vec3(0.150, 0.140, 0.125); }  // gray
	if (n < 0.86) { return vec3(0.300, 0.265, 0.205); }  // painted cream
	if (n < 0.93) { return vec3(0.115, 0.145, 0.130); }  // painted green-gray
	return vec3(0.225, 0.095, 0.062);  // salmon
}

void fragment() {
	float len = wall_of.x;
	float tall = wall_of.y;
	float seed = wall_of.z;
	float fw = max(length(fwidth(wpos)) * 0.6, 0.0005);
	if (abs(wnrm.y) > 0.6) {
		// Flat tar roofs, patched and ponding.
		float n = vnoise(wpos.xz * 0.35) * 0.6 + vnoise(wpos.xz * 1.7) * 0.4;
		ALBEDO = mix(vec3(0.035), vec3(0.09, 0.088, 0.085), n) * mix(0.8, 1.6, step(0.7, hash(floor(wpos.xz / 4.0) + seed)));
		ROUGHNESS = 0.95;
	} else {
		float seed2 = hash(vec2(seed * 91.0, 4.2));
		float seed3 = hash(vec2(seed * 57.0, 8.8));
		vec3 trim = mix(vec3(0.30, 0.275, 0.235), vec3(0.085, 0.078, 0.072), step(0.55, seed2));
		trim = mix(trim, vec3(0.12, 0.05, 0.038), step(0.85, seed2));

		vec2 n2 = normalize(wnrm.xz);
		vec2 t = vec2(-n2.y, n2.x);
		float u = dot(wpos.xz, t);
		float v = wpos.y;
		vec2 buv = vec2(u, -v) / brick_tile;

		// Brick: the picture gives joints and grain, the building its color.
		vec3 base = brick_color(hash(vec2(seed * 33.0, 1.7))) * mix(0.8, 1.15, seed3);
		vec3 wall = base;
		float lum = 0.18;
		if (has_brick) {
			vec3 b = texture(brick_tex, buv).rgb;
			lum = dot(b, vec3(0.35, 0.5, 0.15));
			wall = base * (0.22 + 4.1 * lum);
			wall = mix(wall, b * base * 9.0, 0.35);
		}
		// Whole courses a little off, and patches that were pointed again.
		wall *= mix(0.86, 1.12, vnoise(vec2(u * 0.6, v * 2.2) + seed * 40.0));
		float mended = smoothstep(0.70, 0.74, vnoise(vec2(u, v) * 0.21 + seed * 70.0));
		wall = mix(wall, wall * 0.6 + vec3(0.045, 0.040, 0.034), mended * 0.55);

		float fl = floor(v / floor_h);
		float fy = fract(v / floor_h);
		vec3 col = wall;
		float rough = 0.88;
		float metal = 0.0;
		float brick = 1.0;
		float glass = 0.0;
		vec3 glow = vec3(0.0);
		// How dirty it is here: soot that ran down from sills and cornice, splash from the street.
		float streaks = vnoise(vec2(u * 2.6, v * 0.13 + seed * 9.0)) * 0.6 + vnoise(vec2(u * 7.0, v * 0.3)) * 0.4;
		float soot = smoothstep(0.42, 0.85, streaks) * 0.55 + smoothstep(0.45, 0.8, vnoise(vec2(u, v) * 0.13 + 30.0)) * 0.3;
		soot *= mix(0.6, 1.25, seed2);
		soot += 0.45 * smoothstep(tall - 3.0, tall - 0.6, v) * smoothstep(0.3, 0.7, streaks);

		if (fl < 0.5 && v > 0.0) {
			// Ground floor storefronts: glass or a gate, a sign band, a kick plate.
			float fx6 = fract(u / 6.0);
			float id6 = floor(u / 6.0);
			bool pier = fx6 < 0.06;
			float shut = step(0.52, hash(vec2(id6, seed * 13.0)));
			for (int i = 0; i < 5; i++) {
				shut *= step(2.8, distance(wpos.xz, open_shops[i]));  // these are open for business
			}
			if (!pier && fy > 0.1 && fy < 0.72) {
				if (shut > 0.5) {
					// A roll-down gate: slats with light on their upper edges, rust, and paint on it.
					float slat = fract(v / 0.085);
					float near = 1.0 - smoothstep(0.012, 0.04, fw);
					vec3 steel = mix(vec3(0.16, 0.165, 0.165), vec3(0.10, 0.125, 0.115), step(0.6, hash(vec2(id6, seed + 1.0))));
					steel = mix(steel, vec3(0.13, 0.055, 0.045), step(0.88, hash(vec2(id6, seed + 5.0))));
					col = steel * mix(1.0, mix(0.55, 1.25, smoothstep(0.0, 0.8, slat)), near);
					float rust = smoothstep(0.55, 0.8, vnoise(vec2(u * 1.6, v * 0.7)) * 0.7 + 0.35 * (1.0 - fy));
					col = mix(col, vec3(0.10, 0.045, 0.02), rust * 0.6);
					if (has_graffiti) {
						float r = hash(vec2(id6 * 3.0, seed * 29.0));
						vec4 g = vec4(0.0);
						float wide = mix(2.6, 4.4, hash(vec2(id6, 6.6)));
						vec2 at = vec2(((fx6 - 0.53) * 6.0) / wide + 0.5, (1.35 - v) / wide + 0.5);
						if (r < 0.55) {
							g = spray(floor(r / 0.55 * 8.0), at);
						}
						vec4 tag = spray(8.0 + floor(hash(vec2(id6, seed + 7.0)) * 8.0), vec2((fx6 - 0.1) * 6.0 / 2.6 - hash(vec2(id6, 3.0)), (2.3 - v) / 2.6));
						g = mix(tag, g, g.a);
						col = mix(col, g.rgb * mix(1.0, mix(0.7, 1.1, slat), near), max(g.a, tag.a) * 0.92);
					}
					rough = 0.62;
					metal = 0.15;
				} else if (fy < 0.125 || fy > 0.695 || fx6 < 0.075 || fx6 > 0.985) {
					// Dark recess / frame between the glass and the masonry.
					col = vec3(0.012);
					rough = 0.6;
				} else {
					// Plain dark shop glass; most with a lit room behind it.
					col = vec3(0.02, 0.022, 0.026);
					rough = 0.18;
					glass = 1.0;
					if (hash(vec2(id6, seed + 9.0)) > 0.25) {
						// Under a sign it is what the sign says; the rest have one of the thirteen.
						vec2 middle = wpos.xz + t * (0.5 - fx6) * 6.0;
						int kind = int(texelFetch(shop_kinds, ivec2(floor((middle - kinds_from) / KIND_CELL)), 0).r * 255.0 + 0.5);
						if (kind == 0) {
							kind = 1 + int(hash(vec2(id6, seed + 41.0)) * 11.99);
						}
						vec3 inside = shop_interior(kind, u, v, normalize(wpos - CAMERA_POSITION_WORLD), t, n2, seed, floor_h);
						// Bare tubes in one, warm bulbs in the next.
						vec3 light = mix(vec3(1.0, 0.78, 0.5), vec3(0.82, 1.0, 0.92), hash(vec2(id6, seed + 31.0)));
						col = inside * 0.12;
						glow = inside * light * mix(0.8, 1.35, night);
					}
				}
				brick = 0.0;
			} else if (!pier && fy >= 0.75 && fy < 0.95) {
				// The sign band: painted boards, years old, one color to a shop.
				float sh = hash(vec2(id6, seed + 3.0));
				vec3 paint = sh < 0.17 ? vec3(0.025, 0.11, 0.055) : sh < 0.36 ? vec3(0.24, 0.028, 0.02)
					: sh < 0.52 ? vec3(0.025, 0.055, 0.16) : sh < 0.66 ? vec3(0.38, 0.22, 0.03)
					: sh < 0.80 ? vec3(0.03, 0.03, 0.032) : sh < 0.9 ? vec3(0.30, 0.27, 0.21) : vec3(0.05, 0.13, 0.15);
				float worn = vnoise(vec2(u * 3.0, v * 9.0)) * 0.6 + vnoise(vec2(u * 11.0, v * 23.0)) * 0.4;
				col = paint * mix(0.7, 1.15, worn);
				col = mix(col, vec3(0.13, 0.115, 0.1), smoothstep(0.68, 0.78, worn) * 0.7);
				float edge = 1.0 - span(fy, 0.765, 0.935, fw / floor_h);
				col = mix(col, vec3(0.20, 0.185, 0.155), edge);
				// Some have a strip light over the board.
				glow = col * night * shut_light(id6, seed, shut) * 2.2;
				rough = 0.5;
				brick = 0.0;
				soot += 0.12;
			} else if (fy <= 0.1) {
				col = vec3(0.05, 0.048, 0.046) * (0.5 + 3.0 * lum);
				rough = 0.7;
				brick = 0.0;
			} else if (!pier && fy >= 0.95) {
				col = trim * 0.8;
				brick = 0.0;
			}
			// Paint on the piers and the brick between the shops.
			if (has_graffiti && brick > 0.5) {
				vec4 g = spray(8.0 + floor(hash(vec2(id6, seed + 17.0)) * 8.0), vec2(fx6 * 6.0 / 1.3 + 0.2, (1.9 - v) / 1.3));
				col = mix(col, g.rgb, g.a * 0.85);
			}
			// The street splashes up.
			soot += 0.5 * smoothstep(0.9, 0.0, v + (streaks - 0.5));
		} else if (v > tall - 1.0 && tall < 34.0 && tall > 9.0 && seed3 < 0.75) {
			// A pressed tin cornice on brackets.
			float c = (v - (tall - 1.0));
			vec3 tin = seed2 < 0.4 ? vec3(0.055, 0.05, 0.045) : seed2 < 0.6 ? vec3(0.06, 0.085, 0.07) : seed2 < 0.8 ? vec3(0.13, 0.055, 0.04) : vec3(0.22, 0.2, 0.165);
			float bracket = span(fract(u / 0.9), 0.0, 0.26, fw / 0.9);
			float panel = span(fract(u / 0.9), 0.36, 0.9, fw / 0.9) * span(c, 0.25, 0.55, fw);
			col = tin * (0.75 + 0.55 * span(c, 0.72, 1.0, fw) + 0.35 * bracket * span(c, 0.1, 0.72, fw) - 0.3 * panel);
			col *= 1.0 - 0.6 * span(c, 0.64, 0.73, fw) - 0.45 * span(c, 0.0, 0.07, fw);
			rough = 0.7;
			brick = 0.0;
			soot *= 0.8;
		} else if (len > 1.9) {
			// Whole windows, as many as fit the wall.
			float bays = max(1.0, floor(len / mix(2.0, 2.9, seed) + 0.35));
			float bay_w = len / bays;
			float bay = floor(UV.x / bay_w);
			float x = UV.x - (bay + 0.5) * bay_w;  // meters from the window's middle
			float y = fy * floor_h;
			float hw = min(mix(0.44, 0.60, seed2), bay_w * 0.36);
			float y0 = 0.88;
			float y1 = mix(2.62, 2.86, seed3);
			float r = hash(vec2(bay, fl) + seed * 170.0);
			float r2 = hash(vec2(bay * 3.1, fl) + seed * 90.0);
			// A stone lintel (or a brick arch) and a sill, each with its shadow.
			float lintel = span(x, -hw - 0.12, hw + 0.12, fw) * span(y, y1, y1 + 0.24, fw);
			float sill = span(x, -hw - 0.09, hw + 0.09, fw) * span(y, y0 - 0.13, y0, fw);
			col *= 1.0 - 0.55 * span(x, -hw - 0.09, hw + 0.09, fw) * span(y, y0 - 0.24, y0 - 0.13, fw);
			// What the rain washed off the sill.
			soot += 0.75 * span(abs(x), hw - 0.3, hw + 0.13, 0.12) * smoothstep(y0 - 1.0, y0 - 0.15, y) * step(y, y0) * smoothstep(0.25, 0.6, streaks);
			col = mix(col, trim * (0.7 + 1.6 * lum), max(lintel, sill));
			brick *= 1.0 - max(lintel, sill);
			float win = span(x, -hw, hw, fw) * span(y, y0, y1, fw);
			if (win > 0.0) {
				float frame_w = 0.055;
				float mid = (y0 + y1) * 0.5;
				float pane = span(abs(x), -1.0, hw - frame_w, fw) * span(y, y0 + frame_w, y1 - frame_w, fw) * (1.0 - span(y, mid - 0.035, mid + 0.035, fw));
				vec3 frame = seed3 < 0.3 ? vec3(0.03, 0.045, 0.038) : seed3 < 0.7 ? vec3(0.21, 0.20, 0.18) : vec3(0.045, 0.043, 0.042);
				vec3 in_col = vec3(0.012, 0.015, 0.018) + vec3(0.012, 0.015, 0.02) * r;
				float curtain = 0.0;
				if (r > 0.94) {  // boarded or bricked up
					in_col = mix(vec3(0.13, 0.095, 0.06), base * 0.8, step(0.97, r)) * (0.7 + 0.5 * vnoise(vec2(x * 14.0, y * 2.0)));
					frame = in_col * 0.6;
				} else {
					// A shade pulled down some of the way, or curtains at the sides.
					vec3 cloth = r2 < 0.35 ? vec3(0.24, 0.215, 0.16) : r2 < 0.55 ? vec3(0.13, 0.13, 0.13) : r2 < 0.7 ? vec3(0.15, 0.04, 0.035)
						: r2 < 0.85 ? vec3(0.05, 0.075, 0.11) : vec3(0.28, 0.265, 0.235);
					if (r > 0.35) {
						curtain = r2 < 0.6 ? span(y, mix(y0, y1, fract(r * 7.0) * 0.95), y1, fw)
							: 1.0 - span(abs(x), -1.0, hw * mix(0.2, 0.75, fract(r * 7.0)), fw);
						cloth *= 0.8 + 0.25 * sin(x * 48.0) * (1.0 - smoothstep(0.02, 0.06, fw));
					}
					in_col = mix(in_col, cloth * 0.45, curtain);
					glass = pane;
					// After dark, somebody's home here and there: bulbs, tubes, a TV.
					float home = hash(vec2(bay * 5.7, fl * 1.9) + seed * 110.0);
					if (night > 0.0 && home < 0.27) {
						vec3 lamp = home < 0.15 ? vec3(1.0, 0.62, 0.27) : home < 0.21 ? vec3(0.95, 0.82, 0.58) : home < 0.245 ? vec3(0.62, 0.85, 0.75) : vec3(0.28, 0.42, 0.95);
						float room = mix(0.35, 1.0, smoothstep(y0, y1, y)) * mix(1.0, 0.62, smoothstep(0.0, hw, abs(x)));
						vec3 seen = mix(vec3(room), cloth * 2.6, curtain);
						glow = lamp * seen * 0.62 * night * pane * mix(0.45, 1.0, hash(vec2(home, 2.0)));
					}
				}
				in_col *= mix(0.35, 1.0, smoothstep(0.0, 0.22, y1 - y));  // set back in the wall
				col = mix(col, mix(frame, in_col, pane), win);
				rough = mix(rough, mix(0.7, 0.18, glass), win);
				brick *= 1.0 - win;
				soot *= 1.0 - win * 0.8;
				glow *= win;
				glass *= win;
			}
			// A stone course over the shops.
			float course = span(v, floor_h, floor_h + 0.22, fw);
			col = mix(col, trim * 0.9, course);
		} else {
			soot += 0.1;
		}
		soot = clamp(soot, 0.0, 0.85);
		col = mix(col, col * 0.30 + vec3(0.006, 0.005, 0.004), soot * (1.0 - glass * 0.6));
		// Bump the brick in world space ourselves: the walls' UVs aren't a picture's, so the
		// built-in NORMAL_MAP path produces garbage (the white static on glass).
		vec3 n_ws = wnrm;
		if (brick > 0.5 && has_brick_nrm) {
			vec2 nm = texture(brick_nrm, buv).rg * 2.0 - 1.0;
			vec3 t3 = vec3(t.x, 0.0, t.y);
			n_ws = normalize(wnrm + (t3 * nm.x - vec3(0.0, 1.0, 0.0) * nm.y) * 0.6);
		}
		NORMAL = normalize((VIEW_MATRIX * vec4(n_ws, 0.0)).xyz);
		if (glass > 0.5) {
			// Cheap sky tint at grazing angles instead of mirror reflections.
			float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
			col += vec3(0.05, 0.06, 0.07) * fres * (1.0 - night);
			SPECULAR = 0.35;
		} else {
			SPECULAR = 0.25;
		}
		ALBEDO = col;
		// The lamps along the street light the lower floors.
		EMISSION = glow + col * street_glow(wpos.xz + n2 * 1.6) * 0.8 / (1.0 + pow(max(v - 2.0, 0.0) / 3.2, 2.0));
		ROUGHNESS = rough;
		METALLIC = metal;
	}
}
