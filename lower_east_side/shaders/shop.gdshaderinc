// What stands along the walls of a shop, seen from the street: through the windows of the houses
// (facade.gdshader) and through the glass of a door (thing.gdshader). Whoever includes it has
// hash(vec2).

vec3 to_lin(vec3 c) { return pow(c, vec3(2.2)); }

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
