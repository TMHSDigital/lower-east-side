extends Node
## An 8-minute day over the run: morning light, dusk, night with lit windows and
## fewer eyes on the street, then dawn. Driven by GameState.elapsed, which is
## saved, so a continued run picks up at the same hour.

const CYCLE := 480.0  # seconds of play per day
const DUSK := 0.5  # fractions of the cycle where each phase starts
const NIGHT := 0.625
const DAWN := 0.875
const NIGHT_HEAT := 0.75  # crimes at night add this share of their heat
# Night looks: a low sky that throws the lamps' orange back, and what falls between them cool
# and dim but still readable.
const NIGHT_SUN := 0.15
const MOON := Color(0.66, 0.72, 0.85)
const NIGHT_AMBIENT := 2.0
const NIGHT_SKY := 0.45
const NIGHT_FOG := Color(0.115, 0.085, 0.07)
const NIGHT_SKY_MAT := 0.16  # the sky material's own brightness, which also lights the street
const NIGHT_EXPOSURE := 1.05
# Days are gray. Now and then the clouds open and the sun comes down hard for a while.
const GRAY_SUN := 0.2  # the share of the sun that comes through them
const GRAY := Color(0.86, 0.92, 1.0)
const OPEN_AMBIENT := 0.62  # the light of the sky while the sun is out: deeper shadows
const BREAK_EVERY := 97.0  # seconds from one opening to the next
const NIGHT_GLOW := 0.8  # bloom on lamp heads and headlights after dark

const StreetLights := preload("res://scripts/street_lights.gd")
const StreetGlow := preload("res://scripts/world/street_glow.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const Signs := preload("res://scripts/signs.gd")

var sun: DirectionalLight3D
var env: Environment
var facade: ShaderMaterial  # the buildings' material, for lit windows
var _sky_mat: Material  # the sky's material, if it has a brightness to turn down
var _sky_prop := ""
var _base := {}
var _dark = null  # null until the first update, then whether it was night
## A shower's dimming of the sky material (weather.gd sets it). Folded in here so the
## material is written by one script only, and only when the value really moves (#89):
## each write to it makes the engine rebuild the sky's reflection maps.
var weather_sky := 1.0
var _sky_written := -1.0
var _signs_d := -1.0  # the darkness the street signs were last dimmed for
const SKY_STEP := 0.004  # relative change in the sky's brightness worth a rewrite
const SIGN_STEP := 0.01  # darkness change worth re-dimming the ~90 street-name signs

## "day", "dusk", "night" or "dawn" at a moment of play.
static func phase(elapsed: float) -> String:
	var f := fposmod(elapsed, CYCLE) / CYCLE
	if f < DUSK:
		return "day"
	if f < NIGHT:
		return "dusk"
	if f < DAWN:
		return "night"
	return "dawn"

## 0 by day, 1 at night, easing smoothly through dusk and dawn.
static func darkness(elapsed: float) -> float:
	var f := fposmod(elapsed, CYCLE) / CYCLE
	if f < DUSK:
		return 0.0
	if f < NIGHT:
		return smoothstep(0.0, 1.0, (f - DUSK) / (NIGHT - DUSK))
	if f < DAWN:
		return 1.0
	return 1.0 - smoothstep(0.0, 1.0, (f - DAWN) / (1.0 - DAWN))

## How open the clouds are at a moment of play: 0 gray, 1 hard sun. A run starts in one.
static func sunny(elapsed: float) -> float:
	var t := fposmod(elapsed + 18.0, BREAK_EVERY) / BREAK_EVERY
	var strength := 1.0 if int((elapsed + 18.0) / BREAK_EVERY) % 3 != 1 else 0.45
	return smoothstep(0.0, 0.1, t) * (1.0 - smoothstep(0.42, 0.58, t)) * strength

## Keeps the day look of the lights it will change, to ease back to it.
func setup(sun_light: DirectionalLight3D, environment: Environment, facade_material: ShaderMaterial) -> void:
	sun = sun_light
	env = environment
	facade = facade_material
	_base = {"sun": sun.light_energy, "sun_color": sun.light_color, "ambient": env.ambient_light_energy,
		"sky": env.background_energy_multiplier, "fog": env.fog_light_color, "exposure": env.tonemap_exposure}
	if env.sky and env.sky.sky_material:
		_sky_mat = env.sky.sky_material
		for prop in ["energy_multiplier", "sky_energy_multiplier"]:  # panorama, procedural
			if prop in _sky_mat:
				_sky_prop = prop
				_base["sky_mat"] = _sky_mat.get(prop)
				break

func _ready() -> void:
	add_to_group("day_night")

func _process(_delta: float) -> void:
	var d := darkness(GameState.elapsed)
	apply(d)
	var dark := d >= 0.5
	if _dark != null and dark != _dark:
		GameState.toast.emit("Evening. Fewer eyes on the street: crimes draw less heat." if dark
			else "Morning. The block is waking up.")
	_dark = dark

## Whether a value that was last written as `last` should be written again as `want`:
## when it moved by at least `step`, or reached either end exactly (so full day and full
## night always land on their true values). A `last` below 0 means never written.
static func needs_write(last: float, want: float, step: float) -> bool:
	if last < 0.0:
		return true
	if is_equal_approx(last, want):
		return false
	return absf(want - last) >= step or want == 0.0 or want == 1.0

## Sets the lights, windows and heat for a darkness from 0 (day) to 1 (night).
func apply(d: float) -> void:
	var open := sunny(GameState.elapsed)
	if sun:
		var day: float = _base.sun * lerpf(GRAY_SUN, 1.0, open)
		# The sun is gone early in the dusk; what is left at night is a little light from above.
		sun.light_energy = lerpf(day, _base.sun * NIGHT_SUN, pow(d, 0.35))
		sun.light_specular = (1.0 - d) * lerpf(0.2, 1.0, open)  # or the wet street would mirror a moon that isn't there
		sun.light_color = GRAY.lerp(_base.sun_color, open).lerp(MOON, d)
	if env:
		env.ambient_light_energy = lerpf(_base.ambient * lerpf(1.0, OPEN_AMBIENT, open), _base.ambient * NIGHT_AMBIENT, d)
		env.background_energy_multiplier = lerpf(_base.sky, _base.sky * NIGHT_SKY, d)
		env.fog_light_color = _base.fog.lerp(NIGHT_FOG, d)
		env.tonemap_exposure = lerpf(_base.exposure, _base.exposure * NIGHT_EXPOSURE, d)
		# Bloom only after dark, so daytime costs and looks the same as before. A high
		# threshold keeps it to the brightest things: lamp heads and headlights.
		env.glow_enabled = d > 0.01
		env.glow_intensity = NIGHT_GLOW * d
		env.glow_hdr_threshold = 1.4
	if _sky_prop != "":
		var want := lerpf(_base.sky_mat, _base.sky_mat * NIGHT_SKY_MAT, d) * weather_sky
		if needs_write(_sky_written, want, SKY_STEP * _base.sky_mat):
			_sky_mat.set(_sky_prop, want)
			_sky_written = want
	if facade:
		facade.set_shader_parameter("night", d)
	StreetLights.glow(d)
	StreetGlow.night(d)
	TrafficCar.lights_on(d)
	if is_inside_tree() and needs_write(_signs_d, d, SIGN_STEP):
		Signs.night(get_tree(), d)
		_signs_d = d
	GameState.heat_scale = lerpf(1.0, NIGHT_HEAT, d)
