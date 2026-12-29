// What stands along the walls of a shop, seen from the street: through the windows of the houses
// (facade.gdshader) and through the glass of a door (thing.gdshader). Whoever includes it has
// hash(vec2) and glow.gdshaderinc.

vec3 to_lin(vec3 c) { return pow(clamp(c, 0.0, 1.0), vec3(2.2)); }

// Pictures of the goods: a row for each kind of shop, eight in a row, each standing on the lower
// edge of its cell.
uniform sampler2D goods_tex : source_color, filter_linear_mipmap, repeat_disable;
const vec2 GOODS_GRID = vec2(8.0, 24.0);

// Shops with shelves along their walls.
bool has_shelves(int kind) {
	return kind == 1 || kind == 2 || kind == 7 || kind == 10 || kind == 11 || kind == 12 || (kind >= 17 && kind <= 23);
}

#ifdef MORE_GOODS
// More of the most common kinds: a row for each, two for a grocery.
uniform sampler2D goods_more : source_color, filter_linear_mipmap, repeat_disable;
const vec2 MORE_GRID = vec2(8.0, 8.0);

// The first of a kind's rows there, or -1.
float more_row(int kind) {
	return kind == 17 ? 0.0 : kind == 1 ? 1.0 : kind == 10 || kind == 15 ? 2.0 : kind == 18 ? 3.0 : kind == 12 ? 4.0 : kind == 3 ? 5.0 : kind == 2 ? 6.0 : kind == 19 ? 7.0 : -1.0;
}
#endif

// Food is cooked or laid out here: white tiles, a steel counter and a menu.
bool cooks(int kind) {
	return kind == 4 || (kind >= 13 && kind <= 16);
}

// The walls of a shop of a kind, and its lamps: the same through the window and the door.
vec3 shop_room(int kind) {
	float k = float(kind);
	vec3 paint = to_lin(vec3(0.42, 0.39, 0.34) + 0.045 * vec3(hash(vec2(k, 3.0)), hash(vec2(k, 5.0)), hash(vec2(k, 7.0))));
	return cooks(kind) || kind == 5 || kind == 6 || kind == 24 ? paint * 1.35 : paint;
}

vec3 shop_lamps(int kind) {
	return mix(vec3(1.0, 0.80, 0.55), vec3(0.88, 1.0, 0.93), step(0.5, hash(vec2(float(kind), 11.0))));
}

// What a shop's lamps make of the things in it: white stays short of burning out (glow.gdshaderinc).
// Only what shines itself, a tube or a flame, is more than 1 before the light falls on it.
vec3 shop_lit(vec3 c, vec3 light) {
	return mix(not_burnt(c * light, 0.26, 0.62), c * light, smoothstep(1.25, 1.5, dot(c, EYE)));
}

// The floor: checkered linoleum, boards or plain tiles, worn by the way in.
vec3 shop_floor(int kind, vec2 at, float px) {
	float k = hash(vec2(float(kind), 13.0));
	float far = smoothstep(0.03, 0.12, px);
	vec3 c;
	if (k < 0.4) {
		float chk = mod(floor(at.x / 0.4) + floor(at.y / 0.4), 2.0);
		c = mix(vec3(0.035, 0.03, 0.026), vec3(0.13, 0.12, 0.10), mix(chk, 0.5, far));
	} else if (k < 0.7) {
		float plank = floor(at.x / 0.11);
		c = vec3(0.11, 0.062, 0.032) * (0.7 + 0.5 * mix(hash(vec2(plank, floor(at.y / 1.3 + hash(vec2(plank, 2.0))))), 0.5, far));
	} else {
		vec2 g = fract(at / 0.3);
		c = vec3(0.12, 0.11, 0.095) * (0.75 + 0.25 * mix(step(0.04, g.x) * step(0.04, g.y), 0.92, far));
	}
	return c * (0.8 + 0.4 * hash(floor(at / 0.4) + 9.0) * (1.0 - far));
}

// How wide a piece of each kind of goods is on a shelf, in meters.
float goods_size(int kind) {
	return kind == 2 ? 0.34 : kind == 3 ? 0.42 : kind == 7 ? 0.34 : kind == 8 ? 0.32 : kind == 9 ? 0.5 : kind == 12 ? 0.36 : kind == 4 ? 0.36 : kind == 10 ? 0.30 : kind == 16 ? 0.46 : kind == 13 || kind == 14 ? 0.32 : 0.27;
}

// Goods side by side on a board: `a` meters along it, `y` meters over it, each `size` wide.
// `px`: meters to a pixel there.
vec4 goods(int kind, float a, float y, float size, float seed, float px) {
	float n = floor(a / size);
	vec2 p = vec2(fract(a / size), 1.0 - y / size);
	if (p.y < 0.0 || p.y > 1.0) {
		return vec4(0.0);
	}
	float three = hash(vec2(floor(n / 3.0), seed));  // the same thing stands three wide
	float one = hash(vec2(n, seed + 3.0));
	if (one < 0.09) {
		return vec4(0.0);  // sold
	}
	vec2 cell = vec2(floor(three * 7.999), float(kind - 1));
	float lod = clamp(log2(px * 128.0 / size), 0.0, 4.0);
	float edge = 0.5 * exp2(lod) / 128.0;  // not into the next picture
#ifdef MORE_GOODS
	float row = more_row(kind);
	if (row >= 0.0) {
		// A shop has nine of what there is for its kind, and the next one others.
		float all = kind == 17 ? 24.0 : 16.0;
		float it = mod(floor(SHOP_OWN * all) + floor(three * 8.999) * (kind == 17 ? 5.0 : 3.0), all);
		if (it >= 8.0) {
			cell = vec2(mod(it, 8.0), row + floor(it / 8.0) - 1.0);
			vec4 m = textureLod(goods_more, (cell + clamp(p, vec2(edge), vec2(1.0 - edge))) / MORE_GRID, lod);
			return vec4(m.rgb * (0.8 + 0.4 * one), smoothstep(0.3, 0.6, m.a));
		}
		cell.x = it;
	}
#endif
	vec4 c = textureLod(goods_tex, (cell + clamp(p, vec2(edge), vec2(1.0 - edge))) / GOODS_GRID, lod);
	if (kind == 16) {
		// Ice: its lumps differ too little in the picture, and what is in their shade is blue.
		float white = smoothstep(0.3, 0.55, min(c.r, min(c.g, c.b)));
		c.rgb = mix(c.rgb, c.rgb * c.rgb * c.rgb * vec3(1.12, 1.25, 1.36), white);
	}
	return vec4(c.rgb * (0.8 + 0.4 * one), smoothstep(0.3, 0.6, c.a));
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

// A kitchen: steel counter, white tiles, and the menu lit up over it. `pans`: 1 if they hang there.
vec3 shop_kitchen(float pans, float a, float y, float cell, float seed) {
	if (y < 1.02) {
		return vec3(0.16, 0.165, 0.17) * (0.55 + 0.45 * y) * (1.0 - 0.5 * step(fract(a / 0.9), 0.02)) + 0.2 * box2(y, 0.97, 1.02);
	}
	vec2 tile = vec2(fract(a / 0.15), fract(y / 0.15));
	vec3 c = vec3(0.26, 0.255, 0.23) * (0.7 + 0.3 * step(0.07, tile.x) * step(0.07, tile.y));
	float pan = fract(a / 0.7);
	c = mix(c, vec3(0.09, 0.09, 0.095), step(length(vec2((pan - 0.5) * 0.7, y - 1.02) * vec2(1.0, 1.3)), 0.2) * step(0.35, hash(vec2(floor(a / 0.7), cell))) * pans);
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
		board = mix(board, mix(vec3(0.45, 0.17, 0.04), vec3(0.7, 0.68, 0.6), step(0.1, dish)), step(dish, 0.14) * pans);
		c = mix(vec3(0.02), board * 1.5, box2(x, 0.03, 0.97) * box2(y, 1.58, 2.09));
	}
	return c;
}

// 1 between a and b, 0 outside, with an edge `w` wide.
float soft(float x, float a, float b, float w) {
	return smoothstep(a - w, a + w, x) * smoothstep(b + w, b - w, x);
}

// Two rows of washers, each with a round door one looks through into the drum. `lean` as for the
// shelves: what is deeper in moves against what is before it.
vec3 shop_washers(float a, float y, float cell, vec3 room, vec2 lean, float px) {
	if (y > 1.97) {
		return room * mix(0.55, 1.0, smoothstep(1.97, 2.2, y));
	}
	lean = clamp(lean, vec2(-1.6), vec2(1.6));
	vec2 id = vec2(floor(a / 0.72), floor(y / 0.975));
	vec2 p = vec2(fract(a / 0.72) * 0.72 - 0.36, mod(y, 0.975) - 0.42);
	float w = max(px, 0.003);
	float own = hash(id + cell * 3.0);
	float r = length(p);
	// The case: white enamel, rounded at its edges, lit from above, darker toward the floor.
	float edge = min(0.348 - abs(p.x), min(0.54 - p.y, p.y + 0.405));
	vec3 c = vec3(0.31, 0.31, 0.295) * (0.72 + 0.32 * smoothstep(-0.42, 0.5, p.y)) * (0.93 + 0.1 * own);
	c *= mix(0.45, 1.0, smoothstep(0.0, 0.028, edge));
	c += 0.10 * soft(p.y, 0.522, 0.534, w) * step(abs(p.x), 0.33);
	c = mix(vec3(0.012), c, smoothstep(-w, w, edge));
	c *= 1.0 - 0.35 * soft(p.y, -0.335, -0.325, w) * step(abs(p.x), 0.33);  // the kick plate
	// The controls, set back under a lip: a dial, a coin slide, a lamp that is on while it runs.
	float board = soft(abs(p.x), -1.0, 0.315, w) * soft(p.y, 0.36, 0.495, w);
	c = mix(c, vec3(0.055, 0.075, 0.125) * (1.0 - 0.6 * smoothstep(0.455, 0.495, p.y)), board);
	float dial = length(p - vec2(-0.2, 0.425));
	c = mix(c, vec3(0.34) * (0.7 + 6.0 * (p.y - 0.425)), smoothstep(0.042 + w, 0.042 - w, dial));
	c = mix(c, vec3(0.03), smoothstep(0.007 + w, 0.007 - w, abs(p.x + 0.2)) * step(dial, 0.036) * step(0.425, p.y));
	c = mix(c, vec3(0.3, 0.29, 0.27), soft(p.x, 0.02, 0.12, w) * soft(p.y, 0.392, 0.462, w));
	c = mix(c, vec3(0.02), soft(p.x, 0.035, 0.105, w) * soft(p.y, 0.421, 0.431, w));
	bool runs = own > 0.45;
	c = mix(c, runs ? vec3(0.9, 0.12, 0.05) : vec3(0.10, 0.02, 0.015), smoothstep(0.014 + w, 0.014 - w, length(p - vec2(0.24, 0.425))));
	// The door stands out: a shadow under it, a steel ring that catches the light above.
	c *= 1.0 - 0.45 * smoothstep(0.33, 0.24, length(p + vec2(0.0, 0.03))) * step(0.262, r);
	float round_ = clamp((r - 0.205) / 0.06, 0.0, 1.0);
	float over = dot(p / max(r, 0.01), vec2(-0.25, 0.97));
	float steel = 0.24 + 0.17 * over * (round_ - 0.35) * 2.0 + 0.22 * pow(clamp(over, 0.0, 1.0), 6.0) * soft(round_, 0.55, 0.8, 0.12);
	c = mix(c, vec3(steel, steel, steel * 0.97), smoothstep(0.265 + w, 0.265 - w, r));
	c = mix(c, vec3(0.2), soft(p.x, 0.225, 0.262, w) * soft(p.y, -0.05, 0.05, w));  // the handle
	float hole = smoothstep(0.205 + w, 0.205 - w, r);
	if (hole > 0.0) {
		// Behind the glass: the rubber lip, the drum's wall and its back, with the wash lying in it.
		vec2 q = p + lean * 0.09;
		vec3 in_ = vec3(0.022, 0.022, 0.024);
		if (length(q) < 0.185) {
			vec2 e = p + lean * 0.34;  // where the look meets the back
			float back = length(e);
			vec2 g = back < 0.2 ? e : normalize(e) * 0.2;
			float far = back < 0.2 ? 1.0 : clamp(0.2 / back, 0.0, 1.0);
			vec2 dots = fract(vec2(atan(g.y, g.x) * 6.0, back < 0.2 ? back * 26.0 : far * 9.0)) - 0.5;
			in_ = vec3(0.10, 0.103, 0.108) * (back < 0.2 ? 0.75 : 0.35 + 0.5 * (1.0 - far)) * (1.0 - 0.55 * step(length(dots), 0.24) * smoothstep(0.012, 0.004, px));
			in_ *= 0.55 + 0.45 * smoothstep(0.18, -0.18, g.y);
			if (hash(id + cell + 5.0) > 0.35) {
				vec2 h = p + lean * 0.16;
				float turn = runs ? TIME * 2.2 + own * 20.0 : own * 6.0;
				float heap = -0.055 + 0.03 * sin(h.x * 24.0 + turn) + 0.022 * sin(h.x * 41.0 - turn * 1.6 + own * 9.0);
				float n = floor(h.x * 11.0 + sin(h.y * 23.0 + own * 9.0 + turn * 0.5) * 0.9 + own * 7.0);
				float dye = hash(vec2(n, own * 31.0));
				vec3 cloth = dye < 0.35 ? vec3(0.27, 0.26, 0.24) : dye < 0.6 ? vec3(0.035, 0.065, 0.16) : dye < 0.8 ? vec3(0.22, 0.045, 0.04) : vec3(0.17, 0.13, 0.05);
				in_ = mix(in_, cloth * (0.55 + 3.2 * (h.y + 0.2)) * (0.8 + 0.25 * sin(h.x * 70.0 + h.y * 30.0)), smoothstep(heap + 0.01, heap - 0.01, h.y));
			}
		}
		// The glass bulges and mirrors the tubes on the ceiling.
		vec2 m = p - lean * 0.05 - vec2(-0.05, 0.10);
		in_ += vec3(0.20, 0.21, 0.20) * soft(m.x + m.y * 0.35, -0.055, 0.035, 0.012) * soft(m.y, -0.028, 0.022, 0.01);
		c = mix(c, in_, hole);
	}
	return c;
}

// Mirrors with a light over each. The chairs before them: shop_people.gdshaderinc.
vec3 shop_mirrors(float a, float y, float cell, vec3 room) {
	float x = fract(a / 1.35) * 1.35 - 0.675;
	vec3 c = y < 1.0 ? room * 0.55 : vec3(0.24, 0.23, 0.2);
	c = mix(c, vec3(0.05), step(abs(x), 0.44) * box2(y, 0.98, 1.92));
	c = mix(c, mix(vec3(0.09, 0.11, 0.12), vec3(0.3, 0.33, 0.33), smoothstep(-0.4, 0.4, x + (y - 1.45) * 0.8)), step(abs(x), 0.4) * box2(y, 1.02, 1.88));
	c = mix(c, vec3(1.7, 1.6, 1.35), step(abs(x), 0.3) * box2(y, 1.97, 2.03));
	c = mix(c, vec3(0.1, 0.06, 0.04), step(abs(x), 0.55) * box2(y, 0.86, 0.92));
	float jar = hash(vec2(floor(a / 0.09), cell));
	c = mix(c, mix(vec3(0.05, 0.15, 0.3), vec3(0.4, 0.35, 0.3), jar), step(abs(x), 0.5) * box2(y, 0.92, 0.97 + 0.1 * jar) * step(0.45, jar));
	return c;
}

// A plain counter along the wall, with this and that on it.
vec3 shop_case(float a, float y, float cell) {
	float thing = hash(vec2(floor(a / 0.11), cell + 3.0));
	vec3 c = mix(vec3(0.05, 0.035, 0.025), vec3(0.2, 0.2, 0.18), step(0.55, y));
	c = mix(c, 0.35 * vec3(thing, 0.6 * fract(thing * 7.0), fract(thing * 3.0)), box2(fract(a / 0.11), 0.2, 0.8) * box2(y, 0.62, 0.66 + 0.1 * thing) * step(0.3, thing));
	return mix(c, vec3(0.42), box2(y, 0.95, 1.0));
}

// A travel agency: posters of places with a sun, a sea and something that stands there.
vec3 shop_posters(float a, float y, float cell, float seed, vec3 room) {
	if (y < 1.0) {
		return shop_case(a, y, cell);
	}
	float n = floor(a / 0.86);
	vec2 p = vec2(fract(a / 0.86), (y - 1.12) / 1.02);
	float h = hash(vec2(n, cell + seed * 5.0));
	float h2 = hash(vec2(n, cell + 17.0));
	if (p.y < 0.0 || p.y > 1.0 || abs(p.x - 0.5) > 0.42) {
		return room * 0.9;
	}
	vec3 low = h < 0.35 ? vec3(0.02, 0.16, 0.22) : h < 0.7 ? vec3(0.03, 0.07, 0.2) : vec3(0.3, 0.19, 0.07);
	vec3 high = h2 < 0.4 ? vec3(0.55, 0.22, 0.05) : h2 < 0.7 ? vec3(0.16, 0.38, 0.55) : vec3(0.42, 0.10, 0.14);
	vec3 pic = mix(low * (0.8 + 0.4 * step(0.5, fract(p.y * 14.0 + sin(p.x * 9.0) * 0.4))), mix(high * 1.3, high * 0.7, p.y), step(0.42, p.y));
	pic = mix(pic, vec3(0.75, 0.6, 0.25), step(length((p - vec2(0.3 + 0.4 * h2, 0.62)) * vec2(0.86, 1.02)), 0.11));
	float x = p.x - 0.32 - 0.36 * h;
	float it = h2 < 0.33 ? step(abs(x), 0.22 * (0.74 - p.y)) : h2 < 0.66 ? step(abs(x + 0.06 * sin(p.y * 6.0)), 0.018) * step(p.y, 0.72) + step(length(vec2(x * (1.0 + 2.0 * step(0.5, fract(atan(p.y - 0.7, x) * 1.3))), p.y - 0.72)), 0.16)
		: step(abs(x), 0.05 + 0.05 * step(0.5, fract(p.y * 7.0))) * step(p.y, 0.8);
	pic = mix(pic, vec3(0.02, 0.025, 0.03), min(it, 1.0) * step(0.3, p.y));
	float word = step(0.2, hash(vec2(floor(p.x * 13.0), n))) * step(abs(p.x - 0.5), 0.33);
	pic = mix(pic, vec3(0.65, 0.6, 0.48), box2(p.y, 0.09, 0.19) * word * step(0.18, fract(p.x * 13.0)));
	return abs(p.x - 0.5) > 0.39 || abs(p.y - 0.5) > 0.475 ? vec3(0.6, 0.57, 0.5) : pic;
}

// A tattoo parlor: sheets of flash, side by side to the ceiling.
vec3 shop_flash(float a, float y, float cell, float seed, vec3 room) {
	if (y < 1.0) {
		return shop_case(a, y, cell);
	}
	vec2 page = vec2(fract(a / 0.44), fract((y - 1.04) / 0.4));
	if (y < 1.04 || y > 2.24 || abs(page.x - 0.5) > 0.47 || abs(page.y - 0.5) > 0.46) {
		return room * 0.55;
	}
	vec2 id = vec2(floor(a / 0.44 * 2.0), floor((y - 1.04) / 0.4 * 2.0));
	vec2 p = fract(vec2(a / 0.44, (y - 1.04) / 0.4) * 2.0) * 2.0 - 1.0;
	float h = hash(id + cell + seed * 5.0);
	vec2 q = vec2(abs(p.x), p.y);
	float heart = length(vec2(q.x - 0.24, q.y - 0.12)) < 0.3 || (q.y < 0.14 && q.x < 0.5 + q.y * 0.85 && q.y > -0.55) ? 1.0 : 0.0;
	float r = length(p);
	float it = h < 0.25 ? heart : h < 0.45 ? step(r, 0.28 + 0.24 * abs(cos(atan(p.y, p.x) * 2.5))) : h < 0.65 ? max(step(q.x, 0.07) * step(q.y, 0.55) * step(-0.5, q.y), box2(r, 0.42, 0.56) * step(p.y, -0.05))
		: h < 0.82 ? step(abs(p.x - 0.3 * sin(p.y * 5.0)), 0.13) * step(abs(p.y), 0.65) : max(step(length(p - vec2(0.0, 0.12)), 0.4), step(q.x, 0.22) * box2(p.y, -0.5, 0.0)) * (1.0 - step(length(q - vec2(0.17, 0.1)), 0.11));
	vec3 ink = fract(h * 13.0) < 0.45 ? vec3(0.42, 0.035, 0.03) : fract(h * 13.0) < 0.75 ? vec3(0.03, 0.03, 0.04) : vec3(0.03, 0.16, 0.10);
	return mix(vec3(0.5, 0.46, 0.36), ink, it);
}

// Where checks are cashed: tellers' windows behind thick glass, each with a slot and a light over it.
vec3 shop_tellers(float a, float y, float cell, float seed, vec3 room) {
	float n = floor(a / 1.3);
	float x = fract(a / 1.3) * 1.3 - 0.65;
	vec3 c = vec3(0.075, 0.05, 0.03) * (0.8 + 0.3 * step(0.04, fract(a / 0.325)));
	c = mix(c, vec3(0.3, 0.29, 0.26), box2(y, 0.98, 1.05));
	if (y > 1.05) {
		vec3 inside = mix(vec3(0.10, 0.105, 0.09), vec3(0.17, 0.18, 0.155), smoothstep(1.05, 1.9, y));
		inside = mix(inside, vec3(0.05, 0.05, 0.055), box2(abs(x + 0.2), 0.0, 0.2) * box2(y, 1.05, 1.32));  // an adding machine
		inside += 0.05 * step(abs(fract((x + y * 0.6) * 1.2 + 0.1 * n) - 0.5), 0.07);  // what the glass mirrors
		c = abs(x) > 0.58 ? vec3(0.13, 0.13, 0.125) : inside;
		c = mix(c, vec3(0.02), step(abs(x), 0.17) * box2(y, 1.07, 1.12));
		c = mix(c, vec3(0.35), box2(length(vec2(x, y - 1.5)), 0.075, 0.095));
		c = y > 2.0 ? room : c;
		float word = step(0.22, hash(vec2(floor(x * 16.0), n + cell))) * step(0.2, fract(x * 16.0));
		vec3 board = mix(vec3(0.62, 0.44, 0.05), vec3(0.03, 0.03, 0.03), word * step(abs(x), 0.44) * box2(y, 2.07, 2.17));
		c = mix(c, board, step(abs(x), 0.56) * box2(y, 2.02, 2.22));
	}
	return c;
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

const float SOFA = 2.4;  // meters from one sofa along the wall to the next

vec3 sofa_cloth(float a, float cell) {
	float h = hash(vec2(floor(a / SOFA), cell));
	return h < 0.3 ? vec3(0.15, 0.03, 0.03) : h < 0.55 ? vec3(0.21, 0.155, 0.08) : h < 0.8 ? vec3(0.04, 0.095, 0.08) : vec3(0.055, 0.075, 0.14);
}

// Sofas and standing lamps, a picture over each. A sofa is a few planes, one before the other: the
// back, the seat, the arms and the front, each where the look meets it (`lean` as for the shelves).
vec3 shop_sofas(float a, float y, float cell, float seed, vec3 room, vec2 lean, float px) {
	lean = clamp(lean, vec2(-1.7), vec2(1.7));
	float own = cell + seed * 3.0;
	float w = max(px, 0.004);
	float n = floor(a / SOFA);
	float x = fract(a / SOFA) * SOFA - 1.05;
	float h = hash(vec2(n, own));
	vec3 c = room * 0.9 * mix(0.45, 1.0, smoothstep(0.0, 0.9, y + 0.5 * smoothstep(0.8, 1.2, abs(x))));
	// The picture: hills under a sky, or a few flat shapes, in a frame that throws a shadow.
	c *= 1.0 - 0.5 * soft(abs(x - 0.02), -1.0, 0.5, 0.03) * soft(y, 1.2, 1.88, 0.03);
	c = mix(c, vec3(0.13, 0.085, 0.035) * (0.7 + 0.8 * step(1.87, y)), soft(abs(x), -1.0, 0.5, w) * soft(y, 1.25, 1.9, w));
	float hill = 1.5 + 0.09 * sin(x * 5.0 + h * 20.0) + 0.04 * sin(x * 13.0 + h * 50.0);
	vec3 pic = y > hill ? mix(vec3(0.42, 0.33, 0.24), vec3(0.16, 0.24, 0.33), smoothstep(hill, 1.85, y)) : mix(vec3(0.05, 0.08, 0.04), vec3(0.16, 0.13, 0.05), h) * (0.6 + 1.6 * (hill - y));
	pic = h > 0.6 ? mix(vec3(0.36, 0.33, 0.27), h > 0.8 ? vec3(0.3, 0.06, 0.04) : vec3(0.04, 0.09, 0.2), step(length(vec2(x + 0.12, y - 1.58)), 0.17) + step(abs(x - 0.2), 0.09) * step(abs(y - 1.55), 0.2)) : pic;
	c = mix(c, pic, soft(abs(x), -1.0, 0.45, w) * soft(y, 1.3, 1.85, w));
	// The top of the back, then the back itself: three cushions, each full in the middle.
	vec2 q = vec2(a, y) - lean * 0.32;
	x = fract(q.x / SOFA) * SOFA - 1.05;
	vec3 cloth = sofa_cloth(q.x, own);
	if (lean.y < -0.02) {
		float z = (0.93 - y) / -lean.y;
		float tx = fract((a - lean.x * z) / SOFA) * SOFA - 1.05;
		c = mix(c, sofa_cloth(a - lean.x * z, own) * 1.25, step(0.0, z) * step(z, 0.32) * step(abs(tx), 0.84));
	}
	float part = abs(fract((x + 0.82) / 0.5467) - 0.5) * 2.0;
	float puff = (1.0 - pow(clamp(part, 0.0, 1.0), 5.0)) * smoothstep(0.93, 0.86, q.y - 0.02 * part);
	c = mix(c, cloth * (0.38 + 0.62 * puff) * mix(0.55, 1.15, smoothstep(0.42, 0.85, q.y)), soft(abs(x), -1.0, 0.84, w) * soft(q.y, 0.3, 0.94 - 0.03 * pow(clamp(part, 0.0, 1.0), 4.0), w));
	// The seat, seen from above, darker where it meets the back and the arms.
	if (lean.y < -0.02) {
		float z = (0.45 - y) / -lean.y;
		if (z > 0.3 && z < 0.86) {
			float sa = a - lean.x * z;
			float sx = fract(sa / SOFA) * SOFA - 1.05;
			float seam = abs(fract((sx + 0.82) / 0.5467) - 0.5) * 2.0;
			c = mix(c, sofa_cloth(sa, own) * 1.45 * mix(0.45, 1.0, smoothstep(0.3, 0.5, z)) * mix(0.5, 1.0, smoothstep(0.84, 0.7, abs(sx))) * (1.0 - 0.5 * smoothstep(0.93, 0.99, seam)), step(abs(sx), 0.84));
		}
		z = (0.66 - y) / -lean.y;  // and the arms
		if (z > 0.0 && z < 0.88) {
			float sx = fract((a - lean.x * z) / SOFA) * SOFA - 1.05;
			c = mix(c, sofa_cloth(a - lean.x * z, own) * 1.35 * mix(0.65, 1.0, smoothstep(0.1, 0.05, abs(abs(sx) - 0.93))), soft(abs(sx), 0.83, 1.03, w));
		}
	}
	// A lamp between two sofas, on a foot, its shade lit from inside.
	vec2 l = vec2(fract((a - lean.x * 0.42) / SOFA) * SOFA - 1.23 + 0.03, y - lean.y * 0.42);
	c = mix(c, vec3(0.14, 0.11, 0.06), soft(abs(l.x), -1.0, 0.012, w * 0.5) * soft(l.y, 0.03, 1.42, w) + soft(abs(l.x), -1.0, 0.13, w) * soft(l.y, 0.02, 0.055, w));
	c = mix(c, vec3(1.5, 1.12, 0.62) * (0.55 + 0.55 * smoothstep(0.24, 0.0, abs(l.x))) * (0.75 + 0.3 * smoothstep(0.2, 0.0, abs(l.y - 1.55))), step(abs(l.x), 0.21 - 0.28 * (l.y - 1.4)) * soft(l.y, 1.4, 1.74, w));
	// The front: the edge of the seat's cushions, the frame under it, and the arms with their scrolls.
	q = vec2(a, y) - lean * 0.88;
	x = fract(q.x / SOFA) * SOFA - 1.05;
	cloth = sofa_cloth(q.x, own);
	float seam = abs(fract((x + 0.82) / 0.5467) - 0.5) * 2.0;
	float roll = 1.0 - pow(clamp(abs((q.y - 0.365) / 0.09), 0.0, 1.0), 3.0);
	vec3 front = q.y > 0.275 ? cloth * (0.45 + 0.6 * roll) * (1.0 - 0.5 * smoothstep(0.92, 0.99, seam)) : cloth * mix(0.35, 0.62, smoothstep(0.08, 0.26, q.y));
	c = mix(c, front, soft(abs(x), -1.0, 0.84, w) * soft(q.y, 0.09, 0.455, w));
	float ax = abs(x) - 0.93;
	float scroll = length(vec2(ax, q.y - 0.575));
	float arm = max(soft(ax, -0.09, 0.09, w) * soft(q.y, 0.09, 0.575, w), smoothstep(0.105 + w, 0.105 - w, scroll));
	vec3 side = cloth * (scroll < 0.105 ? 0.62 + 0.35 * smoothstep(0.105, 0.03, scroll) - 0.3 * soft(scroll, 0.045, 0.055, 0.006) : mix(0.45, 0.75, smoothstep(0.09, 0.5, q.y)) * (1.0 - 0.35 * smoothstep(0.05, 0.09, abs(ax))));
	c = mix(c, side, arm);
	return mix(c, vec3(0.03, 0.017, 0.01), soft(abs(ax), -1.0, 0.03, w) * soft(q.y, 0.0, 0.09, w));
}

const float SHELF = 0.32;  // meters deep

// Shelves full of goods along a wall. `lean`: how far a look at the wall moves along it and up
// for every meter it comes out into the room, so that the boards stand out and the goods on them
// stand behind the edge.
vec3 shop_shelves(int kind, float a, float y, float cell, float seed, vec3 room, vec2 lean, float px) {
	lean = clamp(lean, vec2(-2.5), vec2(2.5));
	float size = goods_size(kind);
	float gap = max(size + 0.08, 0.38);
	float top = 0.22 + gap * floor(1.95 / gap);
	vec2 front = vec2(a, y) - lean * SHELF;
	float fr = (front.y - 0.22) / gap;
	if (front.y > 0.18 && front.y < top + 0.04 && fract(fr + 0.06) < 0.1) {  // a board's edge, with its price tags
		float tag = step(0.3, fract(front.x / 0.27)) * step(fract(front.x / 0.27), 0.55) * step(0.3, hash(vec2(floor(front.x / 0.27), floor(fr + 0.5) + cell)));
		return mix(vec3(0.17, 0.155, 0.13), vec3(0.6, 0.55, 0.35), tag * 0.8);
	}
	if (front.y <= 0.18) {
		return vec3(0.05, 0.045, 0.04);
	}
	vec2 at = vec2(a, y) - lean * SHELF * 0.55;
	float row = floor((at.y - 0.22) / gap);
	vec3 c = room * 0.42;
	if (y > 0.22 && y < top) {
		float dy = fract((y - 0.22) / gap);
		c *= 0.6 + 0.5 * dy;
		vec4 back = goods(kind, a + 0.13, dy * gap, size, row * 7.0 + cell + seed * 13.0 + 40.0, px);
		c = mix(c, back.rgb * 0.45, back.a * step(0.0, row));
	} else if (y >= top) {
		c = room * 0.9;
	}
	if (at.y > 0.22 && at.y < top) {
		vec4 g = goods(kind, at.x, fract((at.y - 0.22) / gap) * gap, size, row * 7.0 + cell + seed * 13.0, px);
		c = mix(c, g.rgb * 0.85, g.a);
	}
	return c;
}

// A wall of the shop, by what it sells (signs.gd, KINDS).
vec3 shop_wall(int kind, float a, float y, float cell, float shop, float seed, vec3 room, vec2 lean, float px) {
	if (kind == 3) {
		return shop_rail(a, y, cell, seed, room);
	} else if (cooks(kind)) {
		return shop_kitchen(kind == 15 || kind == 16 ? 0.0 : 1.0, a, y, cell, seed);
	} else if (kind == 5) {
		return shop_washers(a, y, cell, room, lean, px);
	} else if (kind == 6 || kind == 24) {
		return shop_mirrors(a, y, cell, room);
	} else if (kind == 25) {
		return shop_posters(a, y, cell, seed, room);
	} else if (kind == 26) {
		return shop_flash(a, y, cell, seed, room);
	} else if (kind == 27) {
		return shop_tellers(a, y, cell, seed, room);
	} else if (kind == 8) {
		return shop_records(a, y, cell, room);
	} else if (kind == 9) {
		return shop_sofas(a, y, cell, seed, room, lean, px);
	}
	return shop_shelves(kind, a, y, cell, seed, room, lean, px);
}
