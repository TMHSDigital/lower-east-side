shader_type spatial;
render_mode cull_disabled;
// Tenement facades: brick in many colors with a century of soot on it, whole windows fitted to
// each wall, cornices, storefronts with rooms behind the glass, roll-down gates and graffiti.
// city_builder.gd gives every wall its measures: UV = (meters along the wall, its length),
// UV2 = (the building's height, a number of its own from 0 to 1). The storefronts go by a grid of
// 6 m along the world's axes instead, which signs.gd and graffiti.gd share. COLOR's alpha is under 1 on
// the houses of world/fuller.gd, which have tar paper on their roofs and shops that differ more.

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
varying flat float fuller;  // 1 on those houses, or 0
varying flat vec4 wall_of;  // wall length, height, seed, 1 or -1: the way UV.x runs along the storefronts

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
// What each storefront sells (signs.gd, stock()): one texel to KIND_CELL metres from kinds_from.
// OPEN more than that: a place of the game's own, always open.
uniform sampler2D shop_kinds : hint_default_black, filter_nearest, repeat_disable;
uniform vec2 kinds_from = vec2(0.0);
const float KIND_CELL = 2.0;
const int OPEN = 128;
const int SHUT = 32;  // its gate is down
const int EMPTY = 64;  // and this: nobody to be seen in it
// Where the doors are (world/doors.gd, chart()): one texel to a meter from doors_from.
uniform sampler2D door_map : hint_default_black, filter_nearest, repeat_disable;
uniform vec2 doors_from = vec2(0.0);
const float DOOR_IN = 0.34;  // meters a door is set back in the wall
const float DOOR_TALL = 2.06;  // over it there is a pane as wide as the door, up to the window's top
const float SINGLE = 0.56;  // half as wide as a door with its frame, as in doors.gd
const float DOUBLE = 0.95;
uniform vec2 open_shops[5];  // where main.gd put doors to shops (catalog/shops.gd)

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	fuller = step(COLOR.a, 0.75);
	wall_of = vec4(abs(UV.y), UV2.x, UV2.y, UV.y < 0.0 ? -1.0 : 1.0);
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
// Which shop of its street this is, for more goods in some and not the same as next door.
#define SHOP_OWN hash(vec2(floor(dot(wpos.xz, normalize(vec2(-wnrm.z, wnrm.x))) / 6.0) * 1.7, wall_of.z * 60.0 + 77.0))
#define MORE_GOODS (fuller > 0.5)
#include "res://shaders/shop.gdshaderinc"
#include "res://shaders/shop_people.gdshaderinc"

// What hangs in a shop's window from its top, big enough to be made out from across the street: roast
// ducks, hams and salamis, fish, clothes on a rail, guitars, pans, buckets and balls, beads. `x` meters
// along the front, `y` down from the window's top.
vec4 hung(int kind, float x, float y, float own, float px) {
	float gap = kind == 13 ? 0.31 : kind == 17 ? 0.23 : kind == 16 ? 0.36 : kind == 3 ? 0.20 : kind == 7 ? 0.52 : kind == 11 ? 0.40 : kind == 1 ? 0.36 : kind == 19 ? 0.09 : 0.0;
	if (gap == 0.0 || y < 0.0 || y > 1.45) {
		return vec4(0.0);
	}
	float n = floor(x / gap);
	float r = hash(vec2(n, own + 3.0));
	float r2 = hash(vec2(n, own + 8.0));
	if (hash(vec2(floor(x / 1.45), own)) < (kind == 3 || kind == 13 ? 0.12 : 0.28) || r < 0.08) {
		return vec4(0.0);
	}
	float a = (fract(x / gap) - 0.5) * gap;
	float w = max(px, 0.002);
	vec3 dye = r2 < 0.16 ? vec3(0.62, 0.035, 0.025) : r2 < 0.32 ? vec3(0.03, 0.13, 0.55) : r2 < 0.48 ? vec3(0.70, 0.42, 0.03) : r2 < 0.62 ? vec3(0.04, 0.32, 0.11)
		: r2 < 0.76 ? vec3(0.62, 0.60, 0.54) : r2 < 0.88 ? vec3(0.55, 0.08, 0.28) : vec3(0.04, 0.045, 0.06);
	vec4 c = vec4(vec3(0.06), span(a, -0.004, 0.004, w) * step(y, 0.1));
	if (kind == 19) {  // strings of beads
		float bead = 1.0 - smoothstep(0.013, 0.013 + w, length(vec2(a, (fract(y / 0.03) - 0.5) * 0.03)));
		return vec4(dye, mix(bead, 0.5 * step(abs(a), 0.015), smoothstep(0.005, 0.015, px)) * step(y, 0.35 + 0.35 * r));
	}
	if (kind == 3) {  // clothes, some in the cleaner's plastic
		float long_ = 0.75 + 0.5 * r;
		float half_ = mix(0.02, 0.092, smoothstep(0.07, 0.17, y)) + 0.012 * smoothstep(0.3, 1.2, y);
		float in_ = span(a, -half_, half_, w) * span(y, 0.07, long_, w);
		vec3 cloth = mix(dye, vec3(0.05, 0.055, 0.07), step(0.62, r)) * (0.6 + 0.5 * cos(a * 14.0)) * (0.85 + 0.15 * sin(y * 9.0 + r * 20.0));
		cloth = mix(cloth, vec3(0.75, 0.80, 0.84), (0.16 + 0.5 * span(a, 0.015, 0.035, w) + 0.3 * span(a, -0.06, -0.05, w)) * step(0.45, r2));
		c = vec4(mix(vec3(0.4), cloth, in_), max(in_, span(y, 0.03, 0.055, w)));
		return c;
	}
	if (kind == 7) {  // guitars
		vec2 q = vec2(a, y);
		float body = min(length((q - vec2(0.0, 0.92)) * vec2(1.0, 1.05)) - 0.165, length(q - vec2(0.0, 0.70)) - 0.125);
		float in_ = 1.0 - smoothstep(-w, w, body);
		vec3 wood = mix(r2 < 0.5 ? vec3(0.50, 0.24, 0.07) : r2 < 0.75 ? vec3(0.40, 0.04, 0.025) : vec3(0.04, 0.04, 0.045), vec3(0.02), smoothstep(-0.05, 0.0, body) * 0.7);
		wood = mix(wood, vec3(0.015), 1.0 - smoothstep(0.045, 0.045 + w, length(q - vec2(0.0, 0.76))));
		c = mix(c, vec4(wood, 1.0), in_);
		return mix(c, vec4(vec3(0.10, 0.055, 0.03), 1.0), max(span(a, -0.022, 0.022, w) * span(y, 0.12, 0.70, w), span(a, -0.045, 0.045, w) * span(y, 0.07, 0.2, w)));
	}
	if (kind == 11) {  // frying pans and saws
		float big = 0.10 + 0.07 * r;
		float at = length(vec2(a, y - 0.42 - big));
		c = mix(c, vec4(vec3(0.07, 0.07, 0.075) * (1.0 + 2.5 * smoothstep(big - 0.03, big, at)) + step(0.6, r2) * vec3(0.20, 0.19, 0.18), 1.0), 1.0 - smoothstep(big, big + w, at));
		return mix(c, vec4(dye * 0.8, 1.0), span(a, -0.016, 0.016, w) * span(y, 0.08, 0.44, w));
	}
	if (kind == 1) {  // balls in nets, and buckets
		float drop = 0.12 + 0.3 * hash(vec2(n, own + 5.0));
		vec2 q = vec2(a, y - drop - 0.15);
		float ball = length(q);
		float pail = max(abs(q.x) - 0.145 + 0.18 * (q.y + 0.13), abs(q.y) - 0.13);
		float in_ = 1.0 - smoothstep(-w, w, r > 0.5 ? ball - 0.15 : pail);
		return mix(vec4(vec3(0.3), span(a, -0.004, 0.004, w) * step(y, drop)), vec4(dye * (0.55 + 0.6 * smoothstep(0.2, -0.1, q.y + q.x * 0.6)), 1.0), in_);
	}
	// Meat and fish: `t` from its top to its lower end, `round_` half as wide as it is there.
	float t = (y - 0.08) / (kind == 13 ? 0.56 : kind == 16 ? 0.62 : r > 0.7 ? 0.46 : 0.34 + 0.22 * r);
	float round_ = 0.0;
	vec3 skin;
	if (t >= 0.0 && t <= 1.0) {
		if (kind == 13) {
			round_ = mix(0.028, 0.115, smoothstep(0.22, 0.62, t)) * sqrt(max(1.0 - pow(max(t - 0.62, 0.0) / 0.38, 2.0), 0.0));
		} else if (kind == 16) {
			round_ = t < 0.14 ? 0.07 * (1.0 - t / 0.17) : 0.02 + 0.085 * sin(clamp((t - 0.14) / 0.86, 0.0, 1.0) * 3.14159);
		} else {
			round_ = r > 0.7 ? 0.095 * sin(clamp(pow(clamp(t, 0.0, 1.0), 0.7), 0.0, 1.0) * 3.14159) + 0.012 : 0.038 * sqrt(max(1.0 - pow(clamp(abs(t * 2.0 - 1.0), 0.0, 1.0), 8.0), 0.0));
		}
	}
	skin = kind == 13 ? mix(vec3(0.40, 0.095, 0.02), vec3(0.62, 0.22, 0.045), r) : kind == 16 ? mix(vec3(0.33, 0.37, 0.40), vec3(0.52, 0.17, 0.12), step(0.6, r2))
		: r > 0.7 ? vec3(0.50, 0.20, 0.10) : mix(vec3(0.30, 0.055, 0.035), vec3(0.48, 0.34, 0.27), step(0.4, r2));
	float in_ = round_ > 0.0 ? 1.0 - smoothstep(round_ - w, round_ + w, abs(a)) : 0.0;
	float shade = sqrt(max(1.0 - pow(clamp(abs(a + round_ * 0.25) / max(round_, 0.001), 0.0, 1.0), 2.0), 0.0));
	return mix(c, vec4(skin * (0.4 + 0.85 * shade), 1.0), in_);
}

// Candles in tall glasses, side by side, lit: `y` over what they stand on.
vec4 candles(float x, float y, float own, float px, out float flame) {
	float n = floor(x / 0.105);
	float a = (fract(x / 0.105) - 0.5) * 0.105;
	float r = hash(vec2(n, own));
	float w = max(px, 0.002);
	vec3 c = r < 0.28 ? vec3(0.65, 0.03, 0.025) : r < 0.42 ? vec3(0.65, 0.60, 0.48) : r < 0.58 ? vec3(0.04, 0.12, 0.55) : r < 0.74 ? vec3(0.70, 0.45, 0.04) : r < 0.88 ? vec3(0.03, 0.34, 0.10) : vec3(0.45, 0.05, 0.35);
	float in_ = span(a, -0.036, 0.036, w) * span(y, 0.0, 0.25, w);
	float label = span(a, -0.026, 0.026, w) * span(y, 0.07, 0.17, w);
	flame = in_ * smoothstep(0.17, 0.24, y) * step(0.35, fract(r * 13.0));
	return vec4(mix(c * (0.8 + 0.9 * smoothstep(0.0, 0.25, y)), vec3(0.62, 0.56, 0.42), label * 0.8), in_);
}

// The light in a shop of the houses of world/fuller.gd, by its trade: cold tubes over fish and drugs,
// bulbs over bread and shoes, pink at the nail salon. Its own shade and strength on top of that.
vec3 trade_light(int kind, float own, float own2) {
	vec3 c = kind == 16 || kind == 18 || kind == 5 || kind == 27 ? vec3(0.78, 1.0, 1.06) : kind == 1 || kind == 11 || kind == 3 ? vec3(0.95, 1.05, 0.92)
		: kind == 13 || kind == 22 ? vec3(0.80, 1.10, 0.74) : kind == 10 || kind == 12 || kind == 15 || kind == 4 ? vec3(1.25, 0.86, 0.48) : kind == 24 ? vec3(1.20, 0.78, 0.92)
		: kind == 19 ? vec3(1.30, 0.80, 0.50) : kind == 8 || kind == 26 ? vec3(0.95, 0.68, 1.0) : kind == 2 ? vec3(1.15, 0.92, 0.58) : kind == 7 || kind == 9 ? vec3(1.15, 0.85, 0.55)
		: mix(vec3(1.12, 0.92, 0.66), vec3(0.90, 1.02, 0.94), step(0.5, own));
	return c * mix(0.72, 1.45, own2 * own2);
}

// The colour seen through the glass at wall point (u, v) along world ray d. `door`: its middle in the
// front and half its width; there are no goods in the window there. `busy`: 0 if nobody is
// in, less if there is no register either.
vec3 shop_interior(int kind, float u, float v, vec3 dw, vec2 t, vec2 n2, float seed, float fh, float fw, float eye, vec2 door, float busy) {
	float cell = floor(u / 6.0);
	float shop = hash(vec2(cell, seed + 21.0));
	float x0 = 0.45;
	float x1 = 5.91;
	float y0 = 0.125 * fh;
	float y1 = 0.695 * fh;
	const float ground = 0.05;  // the floor, a step up from the sidewalk
	const float over = 2.75;  // the ceiling, higher than the window
	float depth = mix(3.5, 6.5, hash(vec2(cell, seed + 3.0)));
	vec3 d = vec3(dot(dw.xz, t), dw.y, -dot(dw.xz, n2));
	d.z = max(d.z, 0.02);
	vec3 p = vec3(fract(u / 6.0) * 6.0, v, 0.0);
	vec3 room = shop_room(kind);
	int laid = kind;  // the floor
	if (fuller > 0.5) {  // every shop its own paint, floor and depth
		float own = hash(vec2(cell * 1.3, seed * 60.0 + 5.0));
		vec3 paint = own < 0.16 ? vec3(0.62, 0.56, 0.42) : own < 0.32 ? vec3(0.42, 0.55, 0.47) : own < 0.46 ? vec3(0.45, 0.52, 0.60)
			: own < 0.58 ? vec3(0.62, 0.45, 0.40) : own < 0.72 ? vec3(0.44, 0.30, 0.19) : own < 0.86 ? vec3(0.60, 0.59, 0.55) : vec3(0.60, 0.52, 0.28);
		room = mix(room, to_lin(paint) * 0.8, cooks(kind) ? 0.35 : 0.8);
		laid = kind + 30 * int(own * 37.0);
	}
	// The ledge behind the glass that the goods stand on comes first: what it hides need not be drawn.
	float ledge = y0 + 0.24;
	const float deep = 0.62;
	bool shows = kind != 5 && kind < 25;  // a laundromat has nothing to show
	if (shows && p.y < ledge && abs(p.x - door.x) >= door.y) {  // the board under it
		return room * 0.55 * (0.8 + 0.2 * step(0.04, fract(p.x / 0.9))) * mix(0.62, 1.0, smoothstep(ground, y1, p.y));
	}
	float sl = (ledge - p.y) / (abs(d.y) < 1e-4 ? -1e-4 : d.y);
	bool on_ledge = shows && sl > 0.0 && sl * d.z < deep && abs(p.x + d.x * sl - door.x) > door.y + 0.05
		&& p.x + d.x * sl > x0 && p.x + d.x * sl < x1;
	float sb = depth / d.z;
	float sx = abs(d.x) < 1e-4 ? 1e6 : ((d.x > 0.0 ? x1 : x0) - p.x) / d.x;
	float sy = abs(d.y) < 1e-4 ? 1e6 : ((d.y > 0.0 ? over : ground) - p.y) / d.y;
	float s = min(sb, min(sx, sy));
	s = on_ledge ? min(s, sl) : s;
	vec3 h = p + d * s;
	float px = fw * (1.0 + s / eye);
	vec3 c;
	if (on_ledge && s == sl) {
		c = room * (1.15 - 0.5 * h.z / deep);
	} else if (s == sy && d.y > 0.0) {
		// Ceiling: rows of fluorescent tubes across the room.
		float tube = step(abs(fract(h.z / 1.7) - 0.5), 0.05) * step(0.9, h.x) * step(h.x, 5.4);
		c = mix(room * 0.7, vec3(2.0, 1.9, 1.65), tube);
	} else if (s == sy) {
		// Floor tiles.
		c = shop_floor(laid, h.xz, px / max(-d.y, 0.05));
	} else if (s == sb) {
		c = shop_wall(kind, h.x, h.y, cell, shop, seed, room, d.xy / d.z, px);
	} else {
		c = shop_wall(kind, h.z + (d.x > 0.0 ? 20.0 : 40.0), h.y, cell, shop, seed, room, vec2(d.z, d.y) / max(abs(d.x), 0.02) , px) * 0.8;
	}
	// A counter just inside the glass, up to hip height, on the left of the shop.
	float left = shop < 0.5 ? 0.9 : 2.9;
	vec3 lo = vec3(left, ground, 1.5);
	vec3 hi = vec3(left + 2.2, ground + 0.98, 2.1);
	vec3 inv = 1.0 / mix(d, vec3(1e-4), lessThan(abs(d), vec3(1e-4)));
	vec3 ta = (lo - p) * inv;
	vec3 tb = (hi - p) * inv;
	vec3 tn = min(ta, tb);
	vec3 tf = min(max(ta, tb), vec3(s));
	float sc = max(tn.x, max(tn.y, tn.z));
	bool counter = kind != 5 && kind != 6 && kind != 24;
	float floor_z = s == sy && d.y < 0.0 ? h.z : -1.0;
	bool room_seen = !(on_ledge && s == sl);
	if (room_seen && counter && sc < min(tf.x, min(tf.y, tf.z))) {
		h = p + d * sc;
		s = sc;
		floor_z = -1.0;
		if (sc == tn.y) {
			c = vec3(0.17, 0.15, 0.12);  // the top, under the lamps
		} else {
			float up = h.y - ground;
			float along = sc == tn.z ? h.x : h.z;
			vec3 wood = mix(vec3(0.10, 0.052, 0.026), vec3(0.055, 0.07, 0.075), step(0.5, fract(shop * 7.0)));
			c = wood * (0.75 + 0.35 * step(0.03, fract(along / 0.55)) * step(0.06, up)) * step(0.05, up);
			c = mix(c, vec3(0.2, 0.18, 0.15), step(0.94, up));
			if (sc == tn.z && shop < 0.7 && kind < 25 && up > 0.42 && up < 0.88) {  // a glass case
				c = vec3(0.05, 0.047, 0.04) * (0.6 + up);
				vec4 g = goods(kind, h.x + 0.4 * d.x, up - 0.43, 0.3, cell + 71.0, px);
				c = mix(c, g.rgb * 0.8, g.a);
			}
		}
	}
	// Shelves in the middle of the shop, behind the counter, lower than one's eyes.
	if (fuller > 0.5 && room_seen && has_shelves(kind) && depth > 4.6) {
		vec3 n;
		vec3 half_ = vec3(0.42, 0.68, (depth - 4.3) * 0.5);
		vec3 mid = vec3(left + 1.1, ground + 0.68, 3.4 + half_.z);
		float t = into_box(p, inv, mid, half_, n);
		if (t > 0.0 && t < s) {
			s = t;
			h = p + d * t;
			floor_z = -1.0;
			float up = h.y - ground;
			if (n.y > 0.5) {
				c = room * 0.5;
			} else {
				float at = n.x > 0.5 ? h.z : h.x + 9.0;
				float px2 = fw * (1.0 + s / eye);
				float row = floor((up - 0.08) / 0.42);
				float in_row = up - 0.08 - row * 0.42;
				c = room * 0.22 * (0.7 + in_row);
				vec4 g = goods(kind, at, in_row - 0.03, max(goods_size(kind), 0.27), cell * 3.0 + row * 5.0 + 23.0, px2);
				c = up < 0.08 ? vec3(0.03) : in_row < 0.03 || row > 2.5 ? vec3(0.2, 0.185, 0.155) : mix(c, g.rgb * 0.8, g.a);
				c *= n.x > 0.5 ? 0.8 : 1.0;
			}
		}
	}
	// Who is in, and what stands there with them.
	if (room_seen && px < 0.12) {
		int c6 = int(mod(cell, 6.0));
		int odd = c6 % 2;  // the two sides of a wall between two shops never have the same people
		float r = hash(vec2(cell, seed + 77.0));
		vec4 on = vec4(c, h.y);
		if (counter) {
			float side = r < 0.5 ? 0.72 : 1.48;
			vec4 till = busy < 0.0 ? vec4(0.0) : cash_register(old_register(kind), vec3(left + 2.2 - side, 1.8, ground + 0.98), p, d, inv, px, s);
			if (till.a > 0.0) {
				on = vec4(till.rgb, (p + d * s).y);
				floor_z = -1.0;
			}
			if (busy > 0.0) {
				put(clerk_of(kind, odd), vec3(left + side, 2.52, ground), cell, p, d, eye, px, h.x, floor_z, s, on);
			}
		} else if (kind != 5) {
			// Three chairs before the mirrors. In one there is somebody, with the barber beside them.
			float taken = busy > 0.0 ? floor(r * 2.999) : -1.0;
			float n = clamp(floor((p.x + d.x / d.z * (depth - 1.35) - 2.02) / 1.35 + 0.5), 0.0, 2.0);  // the one looked at
			put(n == taken ? 16 + odd : 18, vec3(1.35 * n + 2.02, depth - 1.35, ground), cell + n, p, d, eye, px, h.x, floor_z, s, on);
			if (taken >= 0.0) {
				put(9 + odd, vec3(1.35 * taken + 2.64, depth - 1.05, ground), cell, p, d, eye, px, h.x, floor_z, s, on);
			}
		}
		// One or two look round, or none.
		float some = counter || kind == 5 ? busy * floor(hash(vec2(cell, seed + 31.0)) * 3.2) : 0.0;
		float free = left < 2.0 ? 4.5 : 1.75;  // the middle of where no counter is
		if (some > 0.0) {
			float r2 = hash(vec2(cell * 2.0, seed + 13.0));
			put(11 + (c6 * 2) % 5, vec3(free + 0.4 + r2 * 0.3, mix(1.4, depth - 1.5, r2), ground), cell + 7.0, p, d, eye, px, h.x, floor_z, s, on);
		}
		if (some > 1.0) {
			float r2 = hash(vec2(cell * 2.0 + 1.0, seed + 13.0));
			put(11 + (c6 * 2 + 1) % 5, vec3(free - 0.65 + r2 * 0.3, depth - 0.8, ground), cell + 14.0, p, d, eye, px, h.x, floor_z, s, on);
		}
		c = on.rgb;
		h.y = on.a;
	}
	// The window itself: two rows of goods on a ledge behind the glass, dearest to the front.
	float big = kind == 3 ? 1.25 : kind == 9 ? 1.05 : kind == 6 ? 0.5 : goods_size(kind) * 1.25;
	float full = cooks(kind) ? 0.75 : 1.0;
	if (shows && fuller > 0.5) {
		// Three steps of them, up to one's chest, under a cloth or bare: the same things side by side.
		float own = hash(vec2(cell * 2.3, seed * 60.0 + 9.0));
		vec3 cover = own < 0.25 ? vec3(0.42, 0.03, 0.025) : own < 0.4 ? vec3(0.04, 0.22, 0.08) : own < 0.6 ? vec3(0.50, 0.47, 0.40) : own < 0.75 ? vec3(0.03, 0.09, 0.30) : own < 0.88 ? vec3(0.50, 0.33, 0.05) : room;
		float size = big * (kind == 3 || kind == 9 ? 0.8 : kind == 23 || kind == 22 ? 0.85 : 1.2);
		int steps = kind == 3 || kind == 9 || kind == 6 || kind == 24 ? 1 : kind == 16 || kind == 13 ? 2 : 3;
		for (int i = steps - 1; i >= 0; i--) {
			float z = 0.14 + 0.17 * float(i);
			vec3 g3 = p + d * (z / d.z);
			float up = g3.y - ledge - 0.21 * float(i);
			if (g3.x < x0 + 0.05 || g3.x > x1 - 0.05 || abs(g3.x - door.x) < door.y + 0.05 || up > size || up < -0.21) {
				continue;
			}
			vec4 g;
			float flame = 0.0;
			if (up < 0.0) {
				g = vec4(cover * (0.75 + 0.9 * (up + 0.21)), i > 0 ? 1.0 : 0.0);
			} else if (kind == 19) {
				g = candles(g3.x + 0.05 * float(i), up, cell + float(i) * 7.0, px, flame);
				g.rgb += vec3(1.6, 0.85, 0.28) * flame;
			} else {
				// Every heap is of one thing, half a meter to a meter of it.
				float at = g3.x + float(i) * size * 0.5;
				g = goods(kind, at, up, size, cell * 5.0 + seed * 17.0 + float(i) * 9.0, px);
				g.rgb = g.rgb * 1.05;
			}
			c = mix(c, g.rgb, g.a);
			h.y = mix(h.y, y1, g.a);
		}
	} else if (shows) {
		for (int i = 1; i >= 0; i--) {
			float z = i == 0 ? 0.16 : 0.44;
			vec3 g3 = p + d * (z / d.z);
			float at = g3.x + (i == 0 ? 0.0 : big * 0.5);
			float n = floor(at / big);
			if (g3.x > x0 + 0.05 && g3.x < x1 - 0.05 && abs(g3.x - door.x) > door.y + 0.05 && hash(vec2(n + cell * 3.0, seed * 7.0 + float(i))) < full * (i == 0 ? 0.62 : 0.85)) {
				vec4 g = goods(kind, at, g3.y - ledge, big, cell * 5.0 + seed * 17.0 + float(i) * 9.0, px);
				c = mix(c, g.rgb * (i == 0 ? 1.05 : 0.85), g.a);
				h.y = mix(h.y, y1, g.a);
			}
		}
	}
	if (fuller > 0.5) {
		vec3 g3 = p + d * (0.34 / d.z);
		vec4 g = hung(kind, g3.x, y1 + 0.02 - g3.y, cell + seed * 9.0, px);
		if (abs(g3.x - door.x) > door.y + 0.1 && g3.x > x0 + 0.1 && g3.x < x1 - 0.1) {
			c = mix(c, g.rgb, g.a);
			h.y = mix(h.y, y1, g.a);
		}
	}
	// Light: dimmer low down.
	c *= mix(0.62, 1.0, smoothstep(ground, y1, h.y));
	return c;
}

// A roof of tar: strips of paper with their seams, gravel, or paint of aluminum over it; mended,
// stained, with water standing in the low places. `m`: meters along the building and across it.
// `cope`: the top of the wall round it.
vec3 tar_roof(vec2 m, float seed, bool cope, float fw, out float rough) {
	float kind = hash(vec2(seed * 71.0, 2.3));
	float grain = mix(hash(floor(m * 90.0)), 0.5, smoothstep(0.004, 0.02, fw));
	float broad = vnoise(m * 0.32 + seed * 50.0);
	float fine = vnoise(m * 2.3 + seed * 20.0) * 0.6 + vnoise(m * 7.0) * 0.4;
	rough = 0.95;
	if (cope) {
		float k = hash(vec2(seed * 43.0, 6.1));
		vec3 c = k < 0.45 ? vec3(0.21, 0.195, 0.165) : k < 0.75 ? vec3(0.17, 0.075, 0.05) : vec3(0.05, 0.05, 0.05);
		return c * mix(0.55, 1.15, fine);
	}
	vec3 tar = vec3(0.050, 0.049, 0.048);
	const float wide = 0.92;
	float strip = floor(m.y / wide);
	float across = fract(m.y / wide) * wide;
	float run = m.x / 9.0 + hash(vec2(strip, seed * 31.0));
	float own = hash(vec2(strip * 3.0 + 1.0, floor(run) + seed * 17.0));
	float lap = max(span(across, 0.0, 0.07, fw), span(fract(run) * 9.0, 0.0, 0.08, fw));
	float lip = span(across, 0.07, 0.1, fw);
	vec3 c;
	if (kind < 0.45) {
		c = tar * mix(0.95, 2.1, own) * (0.75 + 0.5 * grain);
		c = mix(c, vec3(0.022), lap * mix(0.6, 1.0, fine));
		c *= 1.0 + 0.35 * lip;
	} else if (kind < 0.8) {
		c = mix(vec3(0.085, 0.078, 0.068), vec3(0.20, 0.185, 0.16), grain * 0.7 + 0.3 * fine);
		c = mix(c, tar * 0.8, smoothstep(0.62, 0.7, fine * 0.6 + broad * 0.4));
	} else {
		c = vec3(0.135, 0.138, 0.138) * mix(0.75, 1.15, own) * (0.9 + 0.2 * grain);
		c = mix(c, tar * 1.3, smoothstep(0.46, 0.62, fine * 0.7 + broad * 0.3));
		c = mix(c, vec3(0.03), lap * smoothstep(0.25, 0.5, fine));
		rough = 0.62;
	}
	// Where it leaked: a square of new tar, brushed over its edges.
	vec2 at = floor(m / 4.6);
	float r = hash(at + seed * 90.0);
	if (r < 0.34) {
		vec2 q = fract(m / 4.6) * 4.6 - vec2(1.7 + 4.0 * r, 2.9 - 3.0 * r);
		q += (vec2(vnoise(m * 5.0), vnoise(m * 5.0 + 9.0)) - 0.5) * 0.16;
		vec2 half_ = vec2(0.35 + 2.8 * fract(r * 7.0) * 0.4, 0.3 + 0.7 * fract(r * 13.0));
		float mend = span(q.x, -half_.x, half_.x, fw + 0.02) * span(q.y, -half_.y, half_.y, fw + 0.02);
		c = mix(c, vec3(0.026, 0.025, 0.025) * (0.7 + 0.6 * fine), mend * 0.92);
		rough = mix(rough, 0.55, mend);
	}
	c *= mix(0.72, 1.12, broad);
	// Puddles, with a rim of dried dirt.
	float low = broad * 0.72 + 0.28 * vnoise(m * 1.1 + 40.0);
	float wet = smoothstep(0.70, 0.73, low);
	c = mix(c, c * 0.6 + vec3(0.045, 0.040, 0.032), smoothstep(0.63, 0.70, low) * 0.6);
	c = mix(c, c * 0.4, wet);
	rough = mix(rough, 0.22, wet);
	return c;
}

// Which door a shop of a kind has: 0 aluminum and glass, 1 painted wood with a pane, 2 steel with a
// small window behind bars, where there is something to steal.
int door_of(int kind) {
	return kind == 2 || kind == 7 || kind == 22 || kind == 23 ? 2
		: kind == 3 || kind == 6 || kind == 8 || kind == 10 || kind == 12 || kind == 15 || kind == 19 || kind == 20 || kind >= 25 ? 1 : 0;
}

// The paint on a shop's sign band and its door.
vec3 paint_of(float sh) {
	return sh < 0.17 ? vec3(0.025, 0.11, 0.055) : sh < 0.36 ? vec3(0.24, 0.028, 0.02)
		: sh < 0.52 ? vec3(0.025, 0.055, 0.16) : sh < 0.66 ? vec3(0.38, 0.22, 0.03)
		: sh < 0.80 ? vec3(0.03, 0.03, 0.032) : sh < 0.9 ? vec3(0.30, 0.27, 0.21) : vec3(0.05, 0.13, 0.15);
}

// One dot of OPEN or CLOSED, letters three wide and five high, at (column, row from the top).
float card_text(vec2 at, bool lit) {
	int l = int(floor(at.x / 4.0));
	int x = int(floor(at.x)) - l * 4;
	int y = int(floor(at.y));
	if (l < 0 || l > (lit ? 3 : 5) || x > 2 || y < 0 || y > 4) {
		return 0.0;
	}
	int bits = lit ? (l == 0 ? 31599 : l == 1 ? 31716 : l == 2 ? 31207 : 27501) : (l == 0 ? 31015 : l == 1 ? 18727 : l == 2 ? 31599 : l == 3 ? 31183 : l == 4 ? 31207 : 27502);
	return float((bits >> (14 - (y * 3 + x))) & 1);
}

// A door in its hole in the wall: `x` meters from its middle at height `v`, `d` the way one looks
// (along the wall, up, in). rgb its color, a: how much of the room behind the glass shows there.
vec4 shop_door(float x, float v, vec3 d, float hw, int look, vec3 paint, float own, float px, bool lit, float top, out float shine) {
	shine = 0.6;
	vec3 jamb = look == 0 ? mix(vec3(0.20, 0.20, 0.195), vec3(0.045, 0.038, 0.032), step(0.6, own)) : look == 1 ? paint * 0.75 : vec3(0.07, 0.072, 0.07);
	float s = DOOR_IN / d.z;
	float side = (hw - sign(d.x) * x) / max(abs(d.x), 1e-4);
	float up = d.y > 0.0 ? (top - v) / max(d.y, 1e-4) : (0.05 - v) / min(d.y, -1e-4);
	if (up < s && up < side) {  // the step, worn, or the soffit
		return vec4(d.y > 0.0 ? jamb * 0.25 : vec3(0.10, 0.096, 0.09) * mix(0.9, 0.45, up / s), 0.0);
	}
	if (side < s) {  // the sides of the hole
		return vec4(jamb * mix(0.8, 0.35, side / s), 0.0);
	}
	vec2 at = vec2(x, v) + d.xy * s;
	float shade = mix(0.5, 1.0, smoothstep(0.0, 0.45, top - at.y)) * mix(0.7, 1.0, smoothstep(0.0, 0.12, hw - abs(at.x)));
	float in_w = hw - 0.05;
	bool two = hw > 0.8;
	float wide = two ? in_w - 0.008 : in_w * 2.0;  // one leaf
	float lx = two ? abs(at.x) - 0.008 : at.x + in_w;  // from its hinge, or from the gap between two
	if (two) {
		lx = wide - lx;
	}
	if (lx < 0.0 || at.y > DOOR_TALL) {
		float over = span(abs(at.x), -1.0, in_w - 0.02, px) * span(at.y, DOOR_TALL + 0.06, top - 0.04, px);
		return vec4(jamb * shade, look == 2 ? 0.0 : over);
	}
	vec3 leaf = jamb;
	float stile = 0.075;
	vec2 pane = vec2(0.47, DOOR_TALL - 0.10);
	if (look == 1) {
		leaf = paint;
		stile = 0.13;
		pane = vec2(0.92, DOOR_TALL - 0.14);
		// A sunk panel below the glass.
		float panel = span(lx, stile, wide - stile, px) * span(at.y, 0.26, 0.80, px);
		float inner = span(lx, stile + 0.03, wide - stile - 0.03, px) * span(at.y, 0.29, 0.77, px);
		leaf *= 1.0 - 0.45 * (panel - inner) - 0.12 * inner;
		leaf = mix(leaf, vec3(0.16, 0.12, 0.05), span(lx, 0.05, wide - 0.05, px) * span(at.y, 0.05, 0.2, px) * 0.8);
	} else if (look == 2) {
		leaf = own < 0.35 ? vec3(0.06, 0.075, 0.065) : own < 0.7 ? vec3(0.11, 0.11, 0.105) : vec3(0.12, 0.04, 0.03);
		stile = 0.24;
		pane = vec2(1.18, 1.80);
		leaf *= 1.0 - 0.5 * (span(lx, 0.05, wide - 0.05, px) * span(at.y, 0.10, DOOR_TALL - 0.05, px) - span(lx, 0.065, wide - 0.065, px) * span(at.y, 0.115, DOOR_TALL - 0.065, px));
		leaf = mix(leaf, vec3(0.2, 0.2, 0.19), span(lx, 0.07, wide - 0.07, px) * span(at.y, 0.12, 0.34, px) * 0.7);
	}
	float glass = span(lx, stile, wide - stile, px) * span(at.y, pane.x, pane.y, px);
	leaf *= 1.0 - 0.6 * (span(lx, stile - 0.018, wide - stile + 0.018, px) * span(at.y, pane.x - 0.018, pane.y + 0.018, px) - glass);
	leaf *= mix(0.45, 1.0, span(lx, 0.006, wide - 0.006, px));  // the gap round it
	if (look == 2) {  // bars
		glass *= 1.0 - 0.9 * span(fract(lx / 0.085), 0.0, 0.22, px / 0.085);
	}
	// What one takes hold of: a long pull, or a knob and its plate.
	float hold = wide - (look == 0 ? 0.035 : 0.075);
	float grip = look == 0 ? span(lx, hold - 0.018, hold + 0.018, px) * span(at.y, 0.86, 1.34, px)
		: span(lx, hold - 0.028, hold + 0.028, px) * span(at.y, 0.94, 1.16, px);
	leaf = mix(leaf, look == 1 ? vec3(0.42, 0.29, 0.10) : vec3(0.42, 0.42, 0.40), grip);
	shine = mix(0.5, 0.3, grip);
	// The card behind the glass.
	if (look != 2 && (!two || at.x > 0.0)) {
		vec2 c = at - vec2(two ? hw * 0.5 : 0.0, 1.58);
		float card = span(c.x, -0.15, 0.15, px) * span(c.y, -0.075, 0.075, px);
		if (card > 0.0) {
			float far = smoothstep(0.008, 0.02, px);
			float text = card_text(vec2(0.125 - c.x, 0.045 - c.y) / vec2(lit ? 0.0167 : 0.0109, 0.018), lit);
			vec3 ink = lit ? vec3(0.45, 0.03, 0.02) : vec3(0.02, 0.05, 0.22);
			vec3 paper = mix(ink, vec3(0.62, 0.59, 0.52), span(c.x, -0.138, 0.138, px) * span(c.y, -0.063, 0.063, px));
			leaf = mix(leaf, mix(paper, ink, mix(text, 0.35, far)), card);
			glass *= 1.0 - card;
		}
	}
	return vec4(leaf * shade, glass);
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
	if (abs(wnrm.y) > 0.6 && fuller > 0.5) {
		ALBEDO = tar_roof(UV, seed, wpos.y > tall - 0.1, fw, ROUGHNESS);
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
		SPECULAR = 0.35;
	} else if (abs(wnrm.y) > 0.6) {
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
			vec2 middle = wpos.xz + t * (0.5 - fx6) * 6.0;
			int kind = int(texelFetch(shop_kinds, ivec2(floor((middle - kinds_from) / KIND_CELL)), 0).r * 255.0 + 0.5);
			bool open = kind >= OPEN;
			kind -= open ? OPEN : 0;
			bool empty = kind >= EMPTY;  // nobody to be seen in it: signs.gd
			kind -= empty ? EMPTY : 0;
			bool down = kind >= SHUT;  // the fronts with a shop: signs.gd says whose gate is down
			kind -= down ? SHUT : 0;
			bool named = down && empty;  // the shop's name is painted on the gate: signs.gd
			for (int i = 0; i < 5; i++) {
				open = open || distance(middle, open_shops[i]) < 1.0;
			}
			float shut = open ? 0.0 : kind > 0 || down ? float(down) : step(0.52, hash(vec2(id6, seed * 13.0)));
			// The door: where the map says, or, off the streets, at one side or the other.
			vec2 door = vec2(0.0, -1.0);  // its middle along the wall, half its width
			float cell0 = id6 * 6.0;
			if (shut < 0.5) {
				float lo = wall_of.w > 0.0 ? u - UV.x : u - len + UV.x;
				float from = max(lo, cell0);
				float to = min(lo + len, cell0 + 6.0);
				vec2 key = wpos.xz + t * ((from + to) * 0.5 - u);
				vec2 told = floor(texelFetch(door_map, ivec2(floor(key - doors_from)), 0).rg * 255.0 + 0.5);
				float faces = floor(atan(n2.y, n2.x) / TAU * 32.0 + 0.5);
				float off = mod(told.g - faces, 32.0);
				if (told.r > 0.5 && (off < 1.5 || off > 30.5)) {
					if (told.r > 61.5 && told.r < 62.5 && !open) {
						shut = 1.0;  // the piece beside it has the door
					} else if (told.r < 61.5) {
						door = vec2(from + (told.r - 1.0) * 0.1, told.g > 31.5 ? DOUBLE : SINGLE);
					}
				} else {
					float a = max(from, cell0 + 0.45) + 0.12 + SINGLE;
					float b = min(to, cell0 + 5.91) - 0.12 - SINGLE;
					if (a <= b) {
						float r = hash(vec2(id6, seed + 61.0));
						door = vec2(r < 0.4 ? a : r < 0.8 ? b : (a + b) * 0.5, SINGLE);
					}
				}
			}
			bool in_door = abs(u - door.x) < door.y && fy < 0.695;
			if (in_door || !pier && fy > 0.1 && fy < 0.72) {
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
						if (r < 0.55 && !named) {
							g = spray(floor(r / 0.55 * 8.0), at);
						}
						vec4 tag = spray(8.0 + floor(hash(vec2(id6, seed + 7.0)) * 8.0), vec2((fx6 - 0.1) * 6.0 / 2.6 - hash(vec2(id6, 3.0)), (2.3 - v) / 2.6));
						g = mix(tag, g, g.a);
						// Darker at night: white paint under a lamp and a lit sign would burn out.
						col = mix(col, g.rgb * mix(1.0, 0.68, night) * mix(1.0, mix(0.7, 1.1, slat), near), max(g.a, tag.a) * 0.92);
					}
					rough = 0.62;
					metal = 0.15;
				} else if (!in_door && (fy < 0.125 || fy > 0.695 || fx6 < 0.075 || fx6 > 0.985 || abs(abs(u - door.x) - door.y) < 0.045 && door.y > 0.0)) {
					// Dark recess / frame between the glass and the masonry.
					col = vec3(0.012);
					rough = 0.6;
				} else {
					// Plain dark shop glass; with a room behind it, in most of them lit.
					col = vec3(0.02, 0.022, 0.026);
					rough = 0.18;
					glass = 1.0;
					vec3 look = normalize(wpos - CAMERA_POSITION_WORLD);
					float eye = max(distance(wpos, CAMERA_POSITION_WORLD), 0.5);
					bool lit = open || hash(vec2(id6, seed + 9.0)) > 0.25;  // the rest are closed, with what daylight falls in
					{
						// Under a sign it is what the sign says; the rest have any of them.
						if (kind == 0) {
							kind = 1 + int(hash(vec2(id6, seed + 41.0)) * 23.99);
						}
						vec3 inside = shop_interior(kind, u, v, look, t, n2, seed, floor_h, fw, eye, vec2(door.x - cell0, door.y), empty ? -1.0 : float(lit));
						vec3 light = fuller > 0.5 ? trade_light(kind, hash(vec2(id6, seed * 60.0 + 15.0)), hash(vec2(id6, seed + 19.0))) : shop_lamps(kind);
						col = inside * 0.12;
						glow = inside * (lit ? light * mix(0.8, 1.35, night) : vec3(0.16, 0.18, 0.2) * mix(1.0, 0.35, night));
						glow = lit ? glow : min(glow, vec3(0.08));  // its tubes are off
						if (in_door) {
							vec3 d = vec3(dot(look.xz, t), look.y, max(-dot(look.xz, n2), 0.02));
							float shine;
							vec4 leaf = shop_door(u - door.x, v, d, door.y, door_of(kind), paint_of(hash(vec2(id6, seed + 3.0))) * 0.8, hash(vec2(id6, seed + 51.0)),
								fw * (1.0 + DOOR_IN / d.z / eye), lit, 0.695 * floor_h, shine);
							col = mix(leaf.rgb, col, leaf.a);
							glow *= leaf.a;
							rough = mix(shine, rough, leaf.a);
							glass = leaf.a > 0.5 ? 1.0 : 0.0;
						}
					}
				}
				brick = 0.0;
			} else if (!pier && fy >= 0.75 && fy < 0.95) {
				// The sign band: painted boards, years old, one color to a shop.
				float sh = hash(vec2(id6, seed + 3.0));
				vec3 paint = paint_of(sh);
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
		} else if (len < 0.01) {
			// The inside of the wall round a roof, tarred at its foot.
			col = mix(col, vec3(0.035) * (0.7 + 0.6 * lum), 1.0 - smoothstep(tall - 0.68, tall - 0.62, v + 0.05 * streaks));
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
