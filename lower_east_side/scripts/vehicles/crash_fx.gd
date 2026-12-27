extends RefCounted
## What a crash looks and sounds like: crumpling metal, breaking glass and flying splinters, and what
## a car knocks over: ringing metal, wood, something soft and coins. A tire that bursts, hisses, flaps
## and is gone, down to the rim (vehicles/tires.gd). And the sounds of a car door. The sounds are made in code; a headless run makes none.

const RATE := 22050
const LONG := {"crunch": 0.75, "glass": 0.9, "door": 0.28, "clang": 0.8, "clatter": 0.6, "thump": 0.35, "coins": 0.9,
	"burst": 0.5, "hiss": 1.7, "flap": 0.16, "scrape": 1.0}  # seconds
static var _sounds := {}
static var _splinter: QuadMesh
static var _spark: QuadMesh

## Plays `name` (one of LONG) at `at`, or where `on` is, on a player of its own that goes when done.
static func play(on: Node3D, name: String, db: float, pitch := 1.0, at := Vector3.INF) -> void:
	if DisplayServer.get_name() == "headless" or not on.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = sound(name)
	p.volume_db = db
	p.pitch_scale = pitch
	p.unit_size = 9.0
	p.max_distance = 90.0
	on.add_child(p)
	if at != Vector3.INF:
		p.global_position = at
	p.play()
	p.finished.connect(p.queue_free)

static func sound(name: String) -> AudioStreamWAV:
	if not _sounds.has(name):
		_sounds[name] = _make(name)
	return _sounds[name]

static func _make(name: String) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var secs: float = LONG[name]
	var out := PackedFloat32Array()
	out.resize(int(secs * RATE))
	# Each is a handful of short rings: [start, pitch, how fast it dies, how loud].
	var rings := []
	match name:
		"crunch":  # sheet metal: low plates that buckle one after another
			for i in 16:
				rings.append([pow(rng.randf(), 2.0) * 0.32, rng.randf_range(90.0, 950.0), rng.randf_range(9.0, 26.0), rng.randf_range(0.1, 0.32)])
		"glass":  # a burst, then pieces falling on the road
			for i in 46:
				rings.append([pow(rng.randf(), 1.7) * 0.6, rng.randf_range(2300.0, 7800.0), rng.randf_range(24.0, 70.0), rng.randf_range(0.03, 0.13)])
		"door":  # the latch, and the door behind it
			rings = [[0.0, 95.0, 22.0, 0.7], [0.0, 210.0, 34.0, 0.3], [0.035, 1450.0, 95.0, 0.12], [0.05, 140.0, 30.0, 0.35]]
		"clang":  # a sheet metal box: it booms, rattles and hits the ground once more
			for hit in [[0.0, 1.0], [0.16, 0.4], [0.27, 0.22]]:
				for f in [148.0, 233.0, 391.0, 547.0, 878.0, 1310.0, 1985.0]:
					rings.append([hit[0], f * rng.randf_range(0.96, 1.05), rng.randf_range(9.0, 15.0) + f * 0.008, hit[1] * 0.2 * pow(200.0 / f, 0.35)])
		"clatter":  # wood and plastic, tumbling
			for i in 13:
				rings.append([pow(rng.randf(), 1.4) * 0.38, rng.randf_range(240.0, 1250.0), rng.randf_range(38.0, 75.0), rng.randf_range(0.14, 0.38)])
		"thump":  # a full bag, a cushion
			rings = [[0.0, 78.0, 21.0, 0.6], [0.0, 121.0, 30.0, 0.3], [0.09, 92.0, 34.0, 0.2]]
		"burst":  # the bang, and the wheel coming down
			rings = [[0.0, 62.0, 13.0, 0.75], [0.0, 97.0, 19.0, 0.4], [0.11, 74.0, 24.0, 0.35], [0.12, 410.0, 60.0, 0.12]]
		"flap":  # loose rubber on the road
			rings = [[0.0, 84.0, 42.0, 0.6], [0.0, 163.0, 60.0, 0.3], [0.03, 118.0, 55.0, 0.25]]
		"scrape":  # the rim on the asphalt: whole turns of each, so that it loops
			for f in [311.0, 547.0, 1180.0, 1873.0, 2651.0, 3420.0]:
				rings.append([0.0, f, 0.0, 0.05 * rng.randf_range(0.7, 1.2)])
		"coins":  # a meter's quarters on the sidewalk
			for i in 26:
				rings.append([0.08 + pow(rng.randf(), 1.3) * 0.6, rng.randf_range(3100.0, 6900.0), rng.randf_range(16.0, 34.0), rng.randf_range(0.03, 0.1)])
	for r in rings:
		var from := int(r[0] * RATE)
		var step: float = TAU * r[1] / RATE
		var fall := exp(-r[2] / RATE)
		var loud: float = r[3]
		var at := rng.randf() * TAU
		for i in range(from, out.size()):
			out[i] += sin(at) * loud
			at += step
			loud *= fall
			if loud < 0.0005:
				break
	var low := 0.0
	var last := 0.0
	var data := PackedByteArray()
	data.resize(out.size() * 2)
	for i in out.size():
		var t := float(i) / RATE
		var x := rng.randf_range(-1.0, 1.0)
		var v := out[i]
		match name:
			"crunch":
				low += 0.09 * (x - low)
				v += low * 2.6 * exp(-t * 11.0) + x * 0.35 * exp(-t * 24.0)
			"glass":
				v += x * 0.4 * exp(-t * 38.0)
			"door":
				low += 0.12 * (x - low)
				v += low * 1.4 * exp(-t * 40.0)
			"clang":
				low += 0.2 * (x - low)
				v += low * 1.1 * exp(-t * 30.0)
			"clatter":
				low += 0.25 * (x - low)
				v += low * 0.9 * exp(-t * 34.0)
			"thump":
				low += 0.06 * (x - low)
				v += low * 3.0 * exp(-t * 19.0)
			"burst":
				low += 0.3 * (x - low)
				v += x * 0.9 * exp(-t * 70.0) + low * 1.9 * exp(-t * 16.0)
			"hiss":  # only the highs of it, thinner as the air runs out
				v = (x - last) * 0.42 * minf(t * 60.0, 1.0) * pow(1.0 - t / secs, 1.6)
				last = x
			"flap":
				low += 0.22 * (x - low)
				v += low * 2.2 * exp(-t * 45.0)
			"scrape":
				low += 0.35 * (x - low)
				v = v * (0.6 + 0.4 * sin(t * TAU * 11.0)) + (x - low) * 0.3 * (0.7 + 0.3 * sin(t * TAU * 7.0))
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	if name == "scrape":
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = out.size()
	return w

## The sparks of a bare rim: a stream of them, thrown back from the road. The caller switches it.
static func sparks() -> CPUParticles3D:
	if _spark == null:
		_spark = QuadMesh.new()
		_spark.size = Vector2(0.014, 0.11)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.vertex_color_use_as_albedo = true
		m.albedo_color = Color(2.2, 1.7, 1.1)
		_spark.material = m
	var p := CPUParticles3D.new()
	p.name = "Sparks"
	p.mesh = _spark
	p.emitting = false
	p.amount = 40
	p.lifetime = 0.45
	p.lifetime_randomness = 0.6
	p.particle_flag_align_y = true
	p.spread = 24.0
	p.gravity = Vector3(0, -9.8, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.4
	var cools := Gradient.new()
	cools.set_color(0, Color(1.0, 0.86, 0.5, 1.0))
	cools.set_color(1, Color(1.0, 0.25, 0.04, 0.0))
	p.color_ramp = cools
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

## Splinters of glass from `at`, thrown along `way`: more of them the `hard`er it was (m/s).
static func splinters(from: Node3D, at: Vector3, way: Vector3, hard: float) -> CPUParticles3D:
	if _splinter == null:
		_splinter = QuadMesh.new()
		_splinter.size = Vector2(0.045, 0.03)
		var m := StandardMaterial3D.new()
		m.albedo_color = Color(0.72, 0.84, 0.82)
		m.metallic_specular = 1.0
		m.roughness = 0.1
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		_splinter.material = m
	var p := CPUParticles3D.new()
	p.name = "Splinters"
	p.mesh = _splinter
	p.amount = clampi(int(hard * 5.0), 20, 90)
	p.lifetime = 1.1
	p.one_shot = true
	p.explosiveness = 0.95
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.5, 0.2, 0.5)
	p.direction = (way + Vector3(0, 0.9, 0)).normalized()
	p.spread = 55.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 2.5 + minf(hard, 20.0) * 0.28
	p.angular_velocity_min = -700.0
	p.angular_velocity_max = 700.0
	p.particle_flag_rotate_y = true
	p.angle_max = 360.0
	p.scale_amount_min = 0.4
	p.scale_amount_max = 1.3
	p.gravity = Vector3(0, -9.8, 0)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	from.get_parent().add_child(p)
	p.global_position = at
	p.emitting = true
	p.finished.connect(p.queue_free)
	return p
