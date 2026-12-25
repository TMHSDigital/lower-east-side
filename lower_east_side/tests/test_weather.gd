extends RefCounted
## Rain showers (weather.gd): the schedule, the fades, wet streets, the look on top
## of day_night.gd, the rain hiss, and the node on a scratch environment.

const GROUP := "weather"
const Weather := preload("res://scripts/weather.gd")

static func run(t: SceneTree) -> void:
	_schedule(t)
	_wetness(t)
	_look(t)
	_noise(t)
	_shader(t)
	await _node(t)
	t._finished.append(GROUP)

static func _schedule(t: SceneTree) -> void:
	t._check(Weather.shower(0, 7).is_empty(), "the first slot of a run is dry")
	t._check(Weather.intensity(0.0, 7) == 0.0 and Weather.intensity(Weather.PERIOD - 1.0, 7) == 0.0,
		"a run starts dry")
	var ok_len := true
	var ok_inside := true
	var gaps := []
	var last_end := 0.0
	for k in range(1, 60):
		var s := Weather.shower(k, 12345)
		ok_len = ok_len and s.length >= Weather.MIN_LENGTH and s.length <= Weather.MAX_LENGTH
		ok_inside = ok_inside and s.start >= k * Weather.PERIOD and s.start + s.length <= (k + 1) * Weather.PERIOD
		if last_end > 0.0:
			gaps.append(s.start - last_end)
		last_end = s.start + s.length
	t._check(ok_len, "showers last 1 to 2 minutes")
	t._check(ok_inside, "each shower stays inside its slot, so showers never overlap")
	t._check(gaps.min() >= 2.0 * Weather.MARGIN, "there is dry weather between showers")
	t._check(gaps.max() < 6.0 * 60.0, "a shower comes every few minutes")
	t._check(Weather.shower(3, 1) == Weather.shower(3, 1), "the same run seed gives the same weather")
	t._check(Weather.shower(3, 1) != Weather.shower(3, 2), "another run gets other weather")
	var s := Weather.shower(2, 99)
	var mid: float = s.start + s.length * 0.5
	t._check(is_equal_approx(Weather.intensity(mid, 99), s.strength), "full strength mid-shower")
	t._check(s.strength >= 0.6 and s.strength <= 1.0, "showers vary in strength")
	t._check(Weather.intensity(s.start - 0.1, 99) == 0.0 and Weather.intensity(s.start + s.length + 0.1, 99) == 0.0,
		"dry just before and after a shower")
	var a := Weather.intensity(s.start + 3.0, 99)
	var b := Weather.intensity(s.start + 10.0, 99)
	t._check(a > 0.0 and a < b and b < s.strength, "rain fades in")
	t._check(Weather.intensity(s.start + s.length - 3.0, 99) < Weather.intensity(s.start + s.length - 10.0, 99),
		"rain fades out")
	t._check(Weather.envelope(Weather.FADE, 90.0) == 1.0 and Weather.envelope(0.0, 90.0) == 0.0
		and Weather.envelope(90.0, 90.0) == 0.0, "the envelope is 0 at the ends and 1 once faded in")
	var smooth := true
	for i in 400:
		var x: float = s.start - 5.0 + i * 0.5
		smooth = smooth and absf(Weather.intensity(x + 0.5, 99) - Weather.intensity(x, 99)) < 0.06
	t._check(smooth, "rain never jumps from one moment to the next")

static func _wetness(t: SceneTree) -> void:
	var w := 0.0
	for i in 10:
		w = Weather.wetness_step(w, 1.0, 1.0)
	t._check(is_equal_approx(w, 10.0 / Weather.WET_RISE), "the streets soak through over WET_RISE seconds")
	for i in 30:
		w = Weather.wetness_step(w, 1.0, 1.0)
	t._check(w == 1.0, "soaked streets stay at full wetness while it rains")
	w = Weather.wetness_step(w, 0.0, 10.0)
	t._check(w > 0.8 and w < 1.0, "the streets stay wet for a while after the rain")
	w = Weather.wetness_step(w, 0.0, Weather.DRY_TIME)
	t._check(w == 0.0, "and dry off within DRY_TIME")
	t._check(Weather.wetness_step(0.8, 0.3, 1.0) < 0.8 and Weather.wetness_step(0.8, 0.3, 100.0) == 0.3,
		"light rain keeps the streets as wet as it is")

static func _look(t: SceneTree) -> void:
	var dry := Weather.look(0.0, 0.0, 0.0)
	t._check(dry.sun == 1.0 and dry.ambient == 1.0 and dry.sky == 1.0 and dry.fog_density == 1.0
		and dry.fog_mix == 0.0 and dry.fog_sky == 0.0 and dry.saturation == 1.0 and dry.wetness == 0.0
		and dry.drops == 0.0 and dry.streak == 0.0 and dry.volume == 0.0 and not dry.reflect,
		"dry weather changes nothing")
	t._check(Weather.look(0.0, 0.0, 0.8).reflect, "streets still wet after a shower keep their reflections")
	var day := Weather.look(1.0, 0.0, 1.0)
	var night := Weather.look(1.0, 1.0, 1.0)
	t._check(day.sun < 1.0 and day.sky < 1.0 and day.fog_density > 1.0 and day.saturation < 1.0,
		"rain greys the light and thickens the fog")
	t._check(day.sun > 0.3 and day.ambient > 0.8, "but keeps the street readable")
	t._check(day.wetness == 1.0 and day.drops == 1.0 and day.volume > 0.0, "full rain soaks, shows every drop and plays")
	t._check(night.fog_color.v < day.fog_color.v, "rain fog is dark at night, not a glowing grey")
	t._check(night.streak < day.streak and night.streak > 0.0 and night.streak_light < day.streak_light,
		"streaks are dimmer at night but still there")
	t._check(Weather.look(2.0, -1.0, 3.0).sun == day.sun and Weather.look(2.0, 0.0, 3.0).wetness == 1.0,
		"the look clamps its inputs")

static func _noise(t: SceneTree) -> void:
	var state := {"rng": RandomNumberGenerator.new()}
	state.rng.seed = 5
	var a := Weather.noise_frames(state, 2000)
	var b := Weather.noise_frames(state, 2000)
	var peak := 0.0
	var energy := 0.0
	var differ := false
	for f in a + b:
		peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
		energy += f.x * f.x
		differ = differ or not is_equal_approx(f.x, f.y)
	t._check(a.size() == 2000, "noise_frames gives the frames asked for")
	t._check(peak <= 1.0, "the rain hiss never clips")
	t._check(energy / 4000.0 > 0.001, "the rain hiss is audible")
	t._check(differ, "the rain hiss is stereo")
	t._check(state.has("lo") and state.has("lo2"), "the filters carry over between buffers")

static func _shader(t: SceneTree) -> void:
	var src := FileAccess.get_file_as_string("res://shaders/street.gdshader")
	t._check("ground.gdshaderinc" in src and "uniform float wetness" in FileAccess.get_file_as_string("res://shaders/ground.gdshaderinc"), "the street shader has a wetness uniform, shared with the sidewalk")
	t._check(ResourceLoader.exists("res://shaders/rain.gdshader"), "the rain streak shader exists")
	var rain_src := FileAccess.get_file_as_string("res://shaders/rain.gdshader")
	t._check("near_fade" in rain_src and "NEAR_CLEAR = 1.5" in rain_src,
		"streaks fade out within 1.5 m of the camera, so none draws as a bar across the lens")

static func _node(t: SceneTree) -> void:
	var env := Environment.new()
	env.fog_density = 0.001
	env.fog_sky_affect = 0.25
	env.ambient_light_energy = 0.5
	var sun := DirectionalLight3D.new()
	sun.light_energy = 2.0
	var street := ShaderMaterial.new()
	street.shader = load("res://shaders/street.gdshader")
	var w := Weather.new()
	w.setup(sun, env, [street])
	w.forced = 1.0
	t.root.add_child(sun)
	t.root.add_child(w)
	await t.process_frame
	await t.process_frame
	t._check(w.rain == 1.0 and w.wetness == 1.0, "--rain holds full rain")
	t._check(is_equal_approx(street.get_shader_parameter("wetness"), 1.0), "the streets get the wetness")
	t._check(env.fog_density > 0.001 and env.fog_density <= 0.001 * Weather.look(1.0, 0.0, 1.0).fog_density + 1e-6,
		"rain thickens the fog from the scene's own, without piling up frame on frame")
	t._check(env.fog_sky_affect > 0.25 and env.adjustment_enabled, "the sky greys and colour drains a little")
	t._check(env.ssr_enabled, "wet streets reflect")
	var rain := w.get_node_or_null("Rain") as GPUParticles3D
	t._check(rain != null and rain.emitting and rain.amount <= Weather.MAX_DROPS, "rain streaks fall, capped")
	var snd := w.get_node_or_null("RainSound") as AudioStreamPlayer
	t._check(snd != null and snd.stream is AudioStreamGenerator and w.sound_on
		and is_equal_approx(snd.volume_db, linear_to_db(Weather.RAIN_VOLUME)), "the rain sound is on, at its volume")
	w.forced = 0.0
	await t.process_frame
	t._check(is_equal_approx(env.fog_density, 0.001) and is_equal_approx(env.fog_sky_affect, 0.25)
		and not env.adjustment_enabled and not env.ssr_enabled, "dry weather puts the fog, colour and reflections back")
	t._check(not rain.emitting and not w.sound_on and not snd.playing, "streaks and sound stop when it is dry")
	t._check(street.get_shader_parameter("wetness") == 0.0, "held dry, the streets are dry")
	w.free()
	sun.free()
