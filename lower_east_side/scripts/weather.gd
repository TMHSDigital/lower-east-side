extends Node3D
## Rain showers: now and then a 1-2 minute shower fades in and out. Streaks fall
## around the camera, the light and sky go greyer, the streets turn dark and glossy
## (the `wetness` uniform in street.gdshader) and dry off slowly afterwards, and a
## rain hiss loops, and walkers hurry and some open umbrellas (pedestrian.gd).
## Atmosphere only: no gameplay rule reads it.
##
## The schedule comes from GameState.elapsed and run_seed, so a continued run gets the
## same weather at the same hour. It runs after day_night.gd each frame (process_priority)
## and scales what that script just set, so the day and night looks stay its own.

const DayNight := preload("res://scripts/day_night.gd")

const PERIOD := 210.0  # seconds: one shower somewhere in each slot of this length
const MIN_LENGTH := 60.0
const MAX_LENGTH := 120.0
const MARGIN := 20.0  # dry seconds kept at both ends of a slot, so showers never touch
const FADE := 15.0  # seconds to fade a shower in, and out
const WET_RISE := 20.0  # seconds for the streets to soak through at full rain
const DRY_TIME := 90.0  # seconds for soaked streets to dry once the rain stops
const CLOUD_LEAD := 15.0  # seconds the sky greys before a shower, and stays grey after it
const MAX_DROPS := 1000  # the particle cap; light rain shows a share of it
const DROP_BOX := 9.0  # half-width of the box the streaks fall in, around a point ahead of the camera
const DROP_LIFE := 0.55  # seconds a streak falls: from DROP_TOP above the camera to just under the street
const DROP_TOP := 9.0
const SSR_STEPS := 32  # ray steps for the wet-street reflections (Godot's default is 64)
const HEAT_FROM := 60.0  # seconds into a hot day (ten in the morning) that the heat comes...
const HEAT_TO := 285.0  # ...and until nightfall
const HEAT_RAMP := 25.0
const HOT_DAYS := 0.4  # share of the days after the second that are hot; the second always is
const HAZE := Color(0.88, 0.72, 0.48)  # what the air looks like then
const MIX_RATE := 22050.0
const RAIN_VOLUME := 0.35  # linear volume of the hiss at full rain
const RAIN_GREY := Color(0.58, 0.6, 0.64)  # fog colour of a grey day
const RAIN_GREY_NIGHT := Color(0.1, 0.11, 0.13)

var sun: DirectionalLight3D
var env: Environment
var street_materials: Array = []  # ShaderMaterials using street.gdshader
var forced := -1.0  # 0..1 holds the rain at that strength (--rain); below 0 follows the schedule
var forced_heat := -1.0  # the same for the heat (--heat)
var heat := 0.0  # 0..1, a heat wave (heat_at); world/hydrants.gd reads it
var rain := 0.0  # current strength, 0..1
var wetness := 0.0  # how wet the streets are, 0..1; lags behind the rain
var sound_on := false  # whether the rain hiss should be heard now

var _base := {}
var _drops: GPUParticles3D
var _drop_mat: ShaderMaterial
var _player: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _noise := {"rng": RandomNumberGenerator.new()}

# ---------------------------------------------------------------- plain functions

## The shower in slot k of a run ({"start", "length", "strength"}), or {} for none.
## Slot 0 has none, so every run starts dry.
static func shower(k: int, run_seed: int) -> Dictionary:
	if k < 1:
		return {}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run_seed, k, "rain"])
	var length := rng.randf_range(MIN_LENGTH, MAX_LENGTH)
	var start := k * PERIOD + rng.randf_range(MARGIN, PERIOD - length - MARGIN)
	return {"start": start, "length": length, "strength": rng.randf_range(0.6, 1.0)}

## 0 outside a shower, rising to 1 over FADE seconds after it starts and falling
## to 0 over the FADE seconds before it ends.
static func envelope(since_start: float, length: float) -> float:
	if since_start <= 0.0 or since_start >= length:
		return 0.0
	return smoothstep(0.0, FADE, since_start) * smoothstep(0.0, FADE, length - since_start)

## Rain strength from 0 (dry) to 1 at a moment of play.
static func intensity(elapsed: float, run_seed: int) -> float:
	var s := shower(floori(elapsed / PERIOD), run_seed)
	if s.is_empty():
		return 0.0
	return envelope(elapsed - s.start, s.length) * s.strength

## How overcast the sky is, 0..1: like intensity, but the clouds come CLOUD_LEAD
## seconds before the rain and leave CLOUD_LEAD seconds after it, so a shower
## doesn't start out of a bright sky. Always at least the rain itself.
static func overcast(elapsed: float, run_seed: int) -> float:
	var s := shower(floori(elapsed / PERIOD), run_seed)
	if s.is_empty():
		return 0.0
	var since: float = elapsed - s.start + CLOUD_LEAD
	return envelope(since, s.length + 2.0 * CLOUD_LEAD) * s.strength

## Whether day k of a run (0 the first) is a hot one.
static func hot_day(k: int, run_seed: int) -> bool:
	if k < 2:
		return k == 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([run_seed, k, "heat"])
	return rng.randf() < HOT_DAYS

## How hot it is at a moment of play, 0..1: on a hot day from ten in the morning until dark.
static func heat_at(elapsed: float, run_seed: int) -> float:
	if not hot_day(floori(elapsed / DayNight.CYCLE), run_seed):
		return 0.0
	var t := fposmod(elapsed, DayNight.CYCLE)
	return smoothstep(HEAT_FROM, HEAT_FROM + HEAT_RAMP, t) * (1.0 - smoothstep(HEAT_TO - HEAT_RAMP, HEAT_TO, t))

## Street wetness after `delta` seconds: soaks up toward the rain quickly, dries slowly.
static func wetness_step(wet: float, rain_now: float, delta: float) -> float:
	if rain_now > wet:
		return minf(rain_now, wet + delta / WET_RISE)
	return maxf(rain_now, wet - delta / DRY_TIME)

## The look for a rain strength r, darkness d (day_night.gd: 0 day, 1 night),
## street wetness and cloud cover (overcast(); below 0 means the same as r).
## Multipliers apply on top of what day_night.gd set this frame.
static func look(r: float, d: float, wet: float, cloud := -1.0) -> Dictionary:
	r = clampf(r, 0.0, 1.0)
	d = clampf(d, 0.0, 1.0)
	var c := r if cloud < 0.0 else clampf(maxf(cloud, r), 0.0, 1.0)
	return {
		"sun": 1.0 - 0.6 * c,  # clouds over the sun (or the moon)
		"glint": 1.0 - c,  # and no mirror image of the sun in the wet street
		"sun_grey": 0.5 * c,  # share of grey in the sunlight
		"ambient": 1.0 - 0.15 * c,
		"sky": 1.0 - 0.35 * c,
		"fog_color": RAIN_GREY.lerp(RAIN_GREY_NIGHT, d),
		"fog_mix": 0.7 * c,
		"fog_density": 1.0 + 1.2 * r,  # times the scene's own: the rain itself, not the clouds
		"fog_sky": 0.55 * c,  # added to how much fog greys the sky
		"saturation": 1.0 - 0.25 * c,
		"wetness": clampf(wet, 0.0, 1.0),
		"raining": r,  # ripples in the puddles
		"reflect": wet > 0.3,  # screen-space reflections on the wet streets
		"drops": r,  # share of MAX_DROPS shown
		# Streak opacity: many faint streaks rather than a few bright sticks, and a
		# light shower shows fewer of them rather than fainter ones.
		"streak": lerpf(0.3, 0.2, d) * minf(1.0, r * 2.0),
		"streak_light": lerpf(1.0, 0.35, d),  # streaks catch less light at night
		"volume": RAIN_VOLUME * r,
	}

## n stereo frames of rain: a soft low hiss plus a brighter high one and the odd
## close drop. `state` keeps the filters between calls.
static func noise_frames(state: Dictionary, n: int) -> PackedVector2Array:
	var rng: RandomNumberGenerator = state.rng
	var out := PackedVector2Array()
	out.resize(n)
	var lo: Vector2 = state.get("lo", Vector2.ZERO)
	var lo2: Vector2 = state.get("lo2", Vector2.ZERO)
	var drop: float = state.get("drop", 0.0)
	for i in n:
		var w := Vector2(rng.randf() * 2.0 - 1.0, rng.randf() * 2.0 - 1.0)
		lo += (w - lo) * 0.3
		lo2 += (lo - lo2) * 0.08
		if rng.randf() < 0.0015:
			drop = rng.randf_range(0.3, 0.8)
		drop *= 0.985
		var s := (lo - lo2 * 0.6) * 0.75 + (w - lo) * 0.12 + w * drop * 0.25
		out[i] = s.clamp(Vector2(-1, -1), Vector2(1, 1))
	state.lo = lo
	state.lo2 = lo2
	state.drop = drop
	return out

# ---------------------------------------------------------------- node

func setup(sun_light: DirectionalLight3D, environment: Environment, streets: Array) -> void:
	sun = sun_light
	env = environment
	street_materials = streets
	if env:
		_base = {"fog_density": env.fog_density, "fog_sky": env.fog_sky_affect,
			"adjust": env.adjustment_enabled, "saturation": env.adjustment_saturation,
			"ssr": env.ssr_enabled}
		if not env.ssr_enabled:
			# Our own reflections, on only while the streets are wet: fewer ray steps than the
			# default 64 (wet asphalt is rough enough to hide it) and a soft fade at the edges.
			env.ssr_max_steps = SSR_STEPS
			env.ssr_fade_in = 0.15
			env.ssr_fade_out = 2.0
			env.ssr_depth_tolerance = 0.5

func _ready() -> void:
	name = "Weather"
	add_to_group("weather")  # pedestrian.gd reads `rain` to hurry and open umbrellas
	process_priority = 10  # after day_night.gd, whose values it scales
	_noise.rng.randomize()
	_drops = GPUParticles3D.new()
	_drops.name = "Rain"
	_drops.amount = MAX_DROPS
	_drops.amount_ratio = 0.0
	_drops.lifetime = DROP_LIFE
	_drops.local_coords = false
	_drops.emitting = false
	_drops.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Drops beyond about 13 m are under a pixel wide and the fog greys them anyway, so
	# the streaks fill a small box close to the camera densely instead of a big one thinly.
	_drops.visibility_aabb = AABB(Vector3(-DROP_BOX - 1, -DROP_TOP - 6, -DROP_BOX - 1),
		Vector3(DROP_BOX * 2 + 2, DROP_TOP + 8, DROP_BOX * 2 + 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(DROP_BOX, 0.5, DROP_BOX)
	pm.direction = Vector3.DOWN
	pm.spread = 1.5
	pm.initial_velocity_min = 22.0
	pm.initial_velocity_max = 27.0
	pm.gravity = Vector3.ZERO
	_drops.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.012, 0.5)
	_drop_mat = ShaderMaterial.new()
	_drop_mat.shader = load("res://shaders/rain.gdshader")
	quad.material = _drop_mat
	_drops.draw_pass_1 = quad
	add_child(_drops)
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.25
	_player = AudioStreamPlayer.new()
	_player.name = "RainSound"
	_player.stream = gen
	add_child(_player)

func _process(delta: float) -> void:
	rain = forced if forced >= 0.0 else intensity(GameState.elapsed, GameState.run_seed)
	wetness = wetness_step(wetness, rain, delta) if forced < 0.0 else rain
	var cloud := forced if forced >= 0.0 else overcast(GameState.elapsed, GameState.run_seed)
	heat = forced_heat if forced_heat >= 0.0 else heat_at(GameState.elapsed, GameState.run_seed)
	apply(look(rain, DayNight.darkness(GameState.elapsed), wetness, cloud))
	_swelter(heat * (1.0 - cloud) * (1.0 - DayNight.darkness(GameState.elapsed)))
	_follow_camera()
	_feed_sound(rain)

## A hot day: the air is thick and yellow, and the light with it.
func _swelter(h: float) -> void:
	if h <= 0.001 or env == null:
		return
	if sun:
		sun.light_color = sun.light_color.lerp(Color(1.0, 0.86, 0.62), 0.55 * h)
		sun.light_energy *= 1.0 + 0.3 * h
	env.fog_light_color = env.fog_light_color.lerp(HAZE, 0.6 * h)
	env.fog_density *= 1.0 + 0.45 * h
	env.fog_sky_affect = minf(1.0, env.fog_sky_affect + 0.12 * h)

## Sets the lights, fog, streets, streaks and sound from a look() result.
func apply(l: Dictionary) -> void:
	if sun:
		sun.light_energy *= l.sun
		sun.light_specular *= l.glint
		sun.light_color = sun.light_color.lerp(Color(0.8, 0.82, 0.86), l.sun_grey)
	if env:
		env.ambient_light_energy *= l.ambient
		env.background_energy_multiplier *= l.sky
		env.fog_light_color = env.fog_light_color.lerp(l.fog_color, l.fog_mix)
		env.fog_density = _base.get("fog_density", env.fog_density) * l.fog_density
		env.fog_sky_affect = minf(1.0, _base.get("fog_sky", 0.0) + l.fog_sky)
		# Screen-space reflections only while the streets are wet: lamps, windows and
		# headlights shine back off the puddles.
		env.ssr_enabled = l.reflect or _base.get("ssr", false)
		var greyed: bool = l.saturation < 0.999
		env.adjustment_enabled = greyed or _base.get("adjust", false)
		env.adjustment_saturation = _base.get("saturation", 1.0) * l.saturation
		# The sky material's own dimming goes through day_night.gd, which writes it only
		# when it changes enough to see (#89).
		var dn := get_tree().get_first_node_in_group("day_night") if is_inside_tree() else null
		if dn:
			dn.weather_sky = l.sky
	for m in street_materials:
		(m as ShaderMaterial).set_shader_parameter("wetness", l.wetness)
		(m as ShaderMaterial).set_shader_parameter("raining", l.get("raining", 0.0))
	if _drops:
		_drops.emitting = l.drops > 0.001
		_drops.amount_ratio = l.drops
		_drop_mat.set_shader_parameter("opacity", l.streak)
		_drop_mat.set_shader_parameter("light", l.streak_light)
	sound_on = l.volume > 0.001
	if _player:
		if sound_on:
			_player.volume_db = linear_to_db(l.volume)
			# Headless runs have no audio to hear, and a stopped stream would linger at exit.
			if not _player.playing and DisplayServer.get_name() != "headless":
				_player.play()
				_playback = _player.get_stream_playback()
		elif _player.playing:
			_player.stop()
			_playback = null

## Keeps the streaks falling in a box above and just ahead of the camera.
func _follow_camera() -> void:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null or _drops == null:
		return
	var ahead := -cam.global_transform.basis.z
	ahead.y = 0.0
	_drops.global_position = cam.global_position + ahead.normalized() * (DROP_BOX - 3.0) + Vector3(0, DROP_TOP, 0)

func _feed_sound(_r: float) -> void:
	if _playback == null:
		return
	var n := _playback.get_frames_available()
	if n > 0:
		_playback.push_buffer(noise_frames(_noise, n))
