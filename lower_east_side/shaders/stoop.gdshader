shader_type spatial;
render_mode cull_disabled;
// The steps up to a house door (scripts/world/stoop.gd), with the lamp beside it.

#include "res://shaders/glow.gdshaderinc"
#include "res://shaders/lamp.gdshaderinc"

uniform sampler2D stone_tex : source_color, filter_linear_mipmap;
uniform vec4 color : source_color = vec4(1.0);
uniform float stone = 0.0;  // 1 stone, 0 paint
uniform float rough = 0.92;
uniform float metal = 0.0;
uniform int what = 0;  // 1 the glass of the door, with the light of the hall behind it, 2 the lamp
uniform vec3 lamp = vec3(0.0);

varying vec3 here;
varying vec3 faces;
varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	here = VERTEX;
	faces = NORMAL;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 c = color.rgb;
	if (stone > 0.5) {
		vec3 k = abs(wnrm) / dot(abs(wnrm), vec3(1.0));
		vec3 p = wpos * 0.6;
		c *= texture(stone_tex, p.xy).rgb * k.z + texture(stone_tex, p.xz).rgb * k.y + texture(stone_tex, p.zy).rgb * k.x;
	}
	vec3 glow = vec3(0.0);
	if (what == 1) {
		if (abs(here.x) < 0.65) {
			// A bulb in the hall behind old curtains: brightest high up in the middle.
			float y = here.y - lamp.y;
			float hall = exp(-dot(vec2(here.x * 1.1, y * 0.75), vec2(here.x * 1.1, y * 0.75)) * 1.6);
			float folds = 0.82 + 0.18 * sin(here.x * 60.0 + 3.0 * sin(here.x * 9.0));
			vec3 cloth = vec3(0.42, 0.34, 0.22) * folds;
			c = mix(c, cloth * 0.16, 0.8);
			glow = BULB * cloth * (0.35 + 2.4 * hall) * glow_on;
		} else {
			c = vec3(0.2, 0.15, 0.07);  // the buzzers
		}
	} else if (what == 2) {
		float jar = step(distance(here, lamp), 0.1);
		c = mix(vec3(0.02), vec3(0.45, 0.42, 0.35), jar);
		glow = BULB * jar * 5.0 * glow_on;
	}
	vec3 light = street_glow(wpos.xz) * 0.5 / (1.0 + pow(clamp((wpos.y - 2.0) / 3.2, 0.0, 9.0), 2.0));
	if (what != 2) {
		light += lamp_light(here, faces * (FRONT_FACING ? 1.0 : -1.0), lamp, 4.0) * 2.2 * glow_on;
	}
	ALBEDO = c;
	EMISSION = glow + c * light;
	ROUGHNESS = rough;
	METALLIC = metal;
}
