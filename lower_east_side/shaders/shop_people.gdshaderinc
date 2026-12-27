// The people in the shops: pictures of the game's own, taken from seven sides, STEP degrees apart,
// with how far each point stands out toward whoever looks. Two pictures at a time are put together
// by that, so that somebody is seen from where one stands, and neither turns nor slides when one
// walks by. 0 to 10 stand behind a counter or a chair, 11 to 15 look round, 16 and 17 sit in a
// barber's chair, 18 is the chair alone.
uniform sampler2D people_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D people_deep : filter_linear, repeat_disable;
const vec2 PERSON = vec2(224.0, 512.0) / 4096.0;  // a cell of the sheet
const float SIDES = 22.0 * 3.14159265 / 180.0;

// Who stands behind the counter in a shop of a kind. The even ones and the odd ones are different people.
int clerk_of(int kind, int odd) {
	int even = kind == 4 || kind == 10 || (kind >= 13 && kind <= 15) ? 2 : kind == 17 || kind == 16 || kind == 20 ? 0
		: kind == 18 ? 6 : kind == 3 || kind == 19 || kind == 21 || kind == 25 || kind == 27 || kind == 1 ? 8 : 4;
	int other = kind == 4 || kind == 13 || kind == 14 || kind == 16 ? 3 : kind == 10 || kind == 15 || kind == 17 || kind == 20 ? 1
		: kind == 18 || kind == 3 || kind == 21 || kind == 25 || kind == 27 || kind == 1 ? 7 : 5;
	return odd == 1 ? other : even;
}

// Shops that never bought a new register.
bool old_register(int kind) {
	return kind == 3 || kind == 7 || kind == 11 || kind == 12 || kind == 19 || kind == 10 || kind == 9;
}

// Somebody at `at` (x, how far in, floor), seen from p on the glass along d; `s` meters on there is
// something already, which hides them or takes their place. Along a front x runs to the left.
vec4 figure(int id, vec3 at, float own, vec3 p, vec3 d, float eye, float px, inout float s) {
	float flat_d = max(length(d.xz), 1e-3);
	vec2 to = at.xy - p.xz;
	if (abs(to.x * d.z - to.y * d.x) > 0.75 * flat_d) {
		return vec4(0.0);
	}
	float axis = dot(to, d.xz) / (flat_d * flat_d);
	float up0 = p.y + d.y * axis - at.z;
	float slant = 0.75 * abs(d.y) / flat_d;
	if (axis < 0.0 || up0 - slant > 2.05 || up0 + slant < -0.05) {
		return vec4(0.0);
	}
	float flip = own < 0.5 && id != 9 && id != 10 && id < 16 ? -1.0 : 1.0;
	vec2 cam = p.xz - d.xz * eye - at.xy;
	float side = clamp(atan(cam.x * flip, -cam.y) / SIDES + 3.0, 0.0, 5.999);
	float first = floor(side);
	float blend = smoothstep(0.42, 0.58, side - first);  // both at once only for a moment: two pictures of a face are a blur
	vec2 size = id >= 16 ? vec2(1.18125, 2.7) : vec2(0.875, 2.0);
	vec4 sum = vec4(0.0);
	float where = 0.0;
	// Nobody stands quite still.
	float sway = id >= 16 ? 0.0 : 0.011 * sin(TIME * 0.6 + own * 40.0) + 0.005 * sin(TIME * 1.37 + own * 90.0);
	for (int k = 0; k < 2; k++) {
		float much = k == 0 ? 1.0 - blend : blend;
		if (much <= 0.0) {
			continue;
		}
		float n = first + float(k);
		float a = (n - 3.0) * SIDES * flip;
		vec2 out_ = vec2(sin(a), -cos(a));
		vec2 right = vec2(-cos(a), -sin(a));
		float into = min(dot(d.xz, out_), -0.05);
		float far = dot(to, out_) / into;
		float t = far;
		n += float(id) * 7.0;
		vec2 cell = vec2(mod(n, 18.0), floor(n / 18.0));
		vec2 uv;
		bool off = false;
		for (int j = 0; j < 3; j++) {
			vec3 q = p + d * t;
			float up = q.y - at.z;
			float lean = sway * up * up * 0.35;
			uv = vec2(dot(q.xz - at.xy, right) * flip / size.x + 0.5 - lean / size.x, 1.0 - (up + 0.02) / size.y);
			off = uv.x < 0.004 || uv.x > 0.996 || uv.y < 0.004 || uv.y > 0.996;
			if (j == 2) {
				break;
			}
			vec2 u2 = clamp(uv, vec2(0.01), vec2(0.99));
			t = far + (textureLod(people_deep, (cell + u2) * PERSON, 0.0).r - 0.5) * 1.2 / into;
		}
		if (off) {
			continue;
		}
		float lod = clamp(log2(px * (id >= 16 ? 190.0 : 256.0)) - 0.6, 0.0, 4.0);
		vec4 c = textureLod(people_tex, (cell + uv) * PERSON, lod);
		// Close by, what the picture has of folds and faces is brought out against its own blur.
		if (lod < 1.5 && c.a > 0.5) {
			vec4 blur = textureLod(people_tex, (cell + uv) * PERSON, lod + 1.6);
			c.rgb = max(c.rgb + (c.rgb - blur.rgb) * 0.75 * (1.0 - lod / 1.5) * smoothstep(0.5, 1.0, blur.a), c.rgb * 0.5);
		}
		c.a *= much;
		sum += vec4(c.rgb * c.a, c.a);
		where += t * c.a;
	}
	if (sum.a < 0.02 || where / sum.a > s) {
		return vec4(0.0);
	}
	if (sum.a > 0.5) {
		s = where / sum.a;
	}
	return vec4(sum.rgb / sum.a * 0.95, sum.a);
}

// The same, laid over `on`, a color and how high up it is, with the dark on the floor under them;
// `x` and `floor_z`: where on the floor one looks, less than 0 if not at the floor.
void put(int id, vec3 at, float own, vec3 p, vec3 d, float eye, float px, float x, inout float floor_z, inout float s, inout vec4 on) {
	if (floor_z > 0.0) {
		on.rgb *= 1.0 - 0.6 * smoothstep(0.42, 0.08, length((vec2(x, floor_z) - at.xy) * vec2(1.0, 1.3)));
	}
	vec4 seen = figure(id, at, hash(vec2(own, 5.0)), p, d, eye, px, s);
	if (seen.a > 0.0) {
		on = mix(on, vec4(seen.rgb, p.y + d.y * s), seen.a);
		floor_z = -1.0;
	}
}

// How far along d a box `half_` wide to each side of `mid` is, or -1; `n`: which way its side there faces.
float into_box(vec3 p, vec3 inv, vec3 mid, vec3 half_, out vec3 n) {
	vec3 a = (mid - half_ - p) * inv;
	vec3 b = (mid + half_ - p) * inv;
	vec3 near = min(a, b);
	vec3 far = max(a, b);
	float t = max(near.x, max(near.y, near.z));
	n = t == near.x ? vec3(1.0, 0.0, 0.0) : t == near.y ? vec3(0.0, 1.0, 0.0) : vec3(0.0, 0.0, 1.0);
	return t < min(far.x, min(far.y, far.z)) ? t : -1.0;
}

// A cash register on the counter at `at`, its back to the street: a gray one with a lit display, or
// an old one of brass and wood with the price behind glass. As figure() for the rest.
vec4 cash_register(bool old, vec3 at, vec3 p, vec3 d, vec3 inv, float px, inout float s) {
	vec3 n;
	vec3 mid = vec3(at.x, at.z + 0.27, at.y);
	if (into_box(p, inv, mid, vec3(0.24, 0.27, 0.24), n) < 0.0) {
		return vec4(0.0);
	}
	vec4 c = vec4(0.0);
	for (int i = 0; i < 4; i++) {
		vec4 b = old ? (i == 0 ? vec4(0.0, 0.06, 0.0, 0.0) : i == 1 ? vec4(0.0, 0.25, 0.02, 0.0) : i == 2 ? vec4(0.0, 0.445, 0.03, 0.0) : vec4(-0.215, 0.27, 0.05, 0.0))
			: (i == 0 ? vec4(0.0, 0.05, 0.0, 0.0) : i == 1 ? vec4(0.0, 0.17, 0.0, 0.0) : i == 2 ? vec4(0.04, 0.30, -0.1, 0.0) : vec4(0.04, 0.395, -0.1, 0.0));
		vec3 h = old ? (i == 0 ? vec3(0.21, 0.06, 0.2) : i == 1 ? vec3(0.185, 0.13, 0.15) : i == 2 ? vec3(0.17, 0.065, 0.07) : vec3(0.015, 0.05, 0.015))
			: (i == 0 ? vec3(0.2, 0.05, 0.2) : i == 1 ? vec3(0.19, 0.07, 0.17) : i == 2 ? vec3(0.02, 0.06, 0.02) : vec3(0.12, 0.045, 0.03));
		vec3 m = vec3(at.x + b.x, at.z + b.y, at.y + b.z);
		float t = into_box(p, inv, m, h, n);
		if (t < 0.0 || t > s) {
			continue;
		}
		s = t;
		vec3 q = p + d * t - m;
		vec2 e = n.x > 0.5 ? vec2(q.z / h.z, q.y / h.y) : n.y > 0.5 ? vec2(q.x / h.x, q.z / h.z) : vec2(q.x / h.x, q.y / h.y);
		vec3 paint = old ? (i == 0 ? vec3(0.075, 0.035, 0.017) : i == 3 ? vec3(0.3, 0.3, 0.28) : vec3(0.17, 0.10, 0.035))
			: (i == 0 || i == 3 ? vec3(0.025, 0.024, 0.022) : vec3(0.21, 0.20, 0.17));
		paint *= n.y > 0.5 ? 1.25 : n.z > 0.5 ? 0.9 : 0.65;
		float rim = max(abs(e.x), abs(e.y));
		if (old && i == 1) {  // a frame in relief, and an arch in it
			paint *= 1.0 - 0.45 * box2(rim, 0.78, 0.86) + 0.35 * box2(length(e * vec2(1.0, 0.8) + vec2(0.0, 0.25)), 0.42, 0.5);
		} else if (old && i == 2 && n.z > 0.5 && rim < 0.86) {  // the price
			paint = mix(vec3(0.03), vec3(0.55, 0.52, 0.44), box2(fract(e.x * 1.5 + 0.5), 0.14, 0.86) * step(abs(e.y), 0.6));
			paint *= 1.0 - 0.8 * box2(fract(e.x * 1.5 + 0.5), 0.36, 0.64) * step(abs(e.y), 0.36);
		} else if (!old && i == 3 && n.z > 0.5 && abs(e.x) < 0.8 && abs(e.y) < 0.6) {
			vec2 g = vec2(fract(e.x * 2.6), e.y);
			paint = mix(vec3(0.0, 0.035, 0.025), vec3(0.08, 0.75, 0.42), box2(g.x, 0.2, 0.8) * step(abs(g.y), 0.4) * (1.0 - box2(g.x, 0.36, 0.64) * box2(abs(g.y), 0.08, 0.28)));
		} else if (!old && i == 1) {
			paint *= 1.0 - 0.35 * box2(fract(e.y * 3.0), 0.0, 0.2) * step(abs(e.x), 0.5) * smoothstep(0.02, 0.005, px);
		}
		c = vec4(paint, 1.0);
	}
	return c;
}
