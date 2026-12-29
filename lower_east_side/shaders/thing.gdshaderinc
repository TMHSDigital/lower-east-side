// The pieces of assets/places (scripts/world/things.gd) and assets/street (street_kit.gd): one sheet
// of pictures for all of a file's, lit at night by the street's lamps and by their own.
// thing.gdshader has all of them but two kinds: DOOR has a shop behind its glass (thing_door), and
// OVER_SHOP hangs over one, dissolves in front of the camera or has a sign's lamps over it
// (thing_over). They are apart because a `discard` alone, or a shader that long, slows down
// everything drawn with it.

#include "res://shaders/glow.gdshaderinc"
#ifdef OVER_SHOP
#include "res://shaders/lamp.gdshaderinc"
#endif

uniform sampler2D sheet : source_color, filter_linear_mipmap;
uniform sampler2D sheet_n : hint_normal, filter_linear_mipmap;
uniform sampler2D sheet_arm : hint_default_white, filter_linear_mipmap;  // roughness in green, metal in blue
uniform vec4 tint : source_color = vec4(1.0);
#ifdef OVER_SHOP
uniform bool fades = false;  // gone right in front of the camera
uniform int what = 0;  // 2: hangs under the lamps of a sign
#endif

#ifdef DOOR
uniform int sells = 1;  // the shop (signs.gd, KINDS)
const vec4 GLASS = vec4(0.8125, 0.5, 0.875, 0.75);  // where glass is on the sheet
#endif
const float LAMPS = 0.95;  // meters from one lamp over a sign to the next

varying vec3 here;
varying vec3 faces;
varying vec3 wpos;
varying float up;  // how far a face looks up, to the lamps
varying flat vec2 stands;

void vertex() {
	here = VERTEX;
	faces = NORMAL;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
	stands = floor(MODEL_MATRIX[3].xz);
}

#ifdef DOOR
float hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

#include "res://shaders/shop.gdshaderinc"

// The room behind the door, from p on the glass along d.
vec3 behind(vec3 p, vec3 d, float eye) {
	float cell = mod(stands.x + stands.y * 3.0, 50.0);
	float shop = hash(vec2(cell, 21.0));
	float in_z = max(-d.z, 0.02);
	float side = d.x > 0.0 ? 1.5 : -1.1;
	float sb = 3.8 / in_z;
	float sx = abs(d.x) < 1e-4 ? 1e6 : (side - p.x) / d.x;
	float sy = abs(d.y) < 1e-4 ? 1e6 : ((d.y > 0.0 ? 2.4 : 0.04) - p.y) / d.y;
	float s = min(sb, min(sx, sy));
	vec3 h = vec3(p.xy + d.xy * s, in_z * s);
	vec3 room = shop_room(sells);
	float px = (eye + s) * 0.0016;
	vec3 c;
	if (s == sy && d.y > 0.0) {
		c = mix(room * 0.7, vec3(2.0, 1.9, 1.65), step(abs(fract(h.z / 1.7) - 0.5), 0.05) * step(abs(h.x - 0.2), 0.7));
	} else if (s == sy) {
		c = shop_floor(sells, h.xz, px / max(-d.y, 0.05));
	} else if (s == sb) {
		c = shop_wall(sells, h.x + 6.0, h.y, cell, shop, 0.3, room, vec2(d.x, d.y) / in_z, px);
	} else {
		c = shop_wall(sells, h.z + (d.x > 0.0 ? 20.0 : 40.0), h.y, cell, shop, 0.3, room, vec2(in_z, d.y) / max(abs(d.x), 0.02), px) * 0.8;
	}
	return c * mix(0.6, 1.0, smoothstep(0.0, 2.4, h.y));
}
#endif

void fragment() {
#ifdef OVER_SHOP
	if (fades) {
		float near = smoothstep(1.8, 3.6, distance(wpos, CAMERA_POSITION_WORLD));
		if (near < fract(52.9829189 * fract(dot(floor(FRAGCOORD.xy), vec2(0.06711056, 0.00583715)))) + 0.001) {
			discard;
		}
	}
#endif
	vec4 arm = texture(sheet_arm, UV);
	vec3 c = texture(sheet, UV).rgb * tint.rgb * COLOR.rgb;
	ROUGHNESS = arm.g;
	SPECULAR = 0.5 * COLOR.a;  // no alpha: dull paint, which mirrors no sky
	METALLIC = arm.b * 0.45 * COLOR.a;  // more, and it is black at night, with nothing to mirror
	NORMAL_MAP = texture(sheet_n, UV).rgb;
	vec3 light = street_glow_on_things(wpos.xz) * (0.56 + 0.26 * clamp(up, 0.0, 1.0)) / (1.0 + pow(clamp((wpos.y - 2.0) / 3.2, 0.0, 9.0), 2.0));
	vec3 glow = vec3(0.0);
	float on = 1.0;
#ifdef DOOR
	if (UV.x > GLASS.x && UV.x < GLASS.z && UV.y > GLASS.y && UV.y < GLASS.w) {
		vec3 eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
		vec3 room = behind(here, normalize(here - eye), distance(here, eye));
		c = room * 0.12;
		glow = shop_lit(room, shop_lamps(sells) * mix(0.8, 1.5, glow_on));
	}
#endif
#ifdef OVER_SHOP
	on = what == 2 ? glow_on : 1.0;
	if (what == 2 && glow_on > 0.0) {
		vec3 n = faces * (FRONT_FACING ? 1.0 : -1.0);
		vec3 lamps = vec3(0.0);
		for (int i = -1; i < 2; i++) {
			vec3 at = vec3(float(i) * LAMPS, 3.6, 0.42);
			lamps += lamp_light(here, n, at, 1.15);
			// The bulb, up in its shade.
			glow += BULB * 5.0 * smoothstep(0.085, 0.05, distance(here, at + vec3(0.0, 0.06, 0.02))) * step(0.1, -n.y);
		}
		light += lamps * 4.5;
	}
#endif
	ALBEDO = c;
	EMISSION = (glow + not_burnt(c * light, 0.16, 0.36)) * on;
}
