extends RefCounted
## What a crash looks and sounds like: crumpling metal, breaking glass and flying splinters. And the
## sounds of a car door. The sounds are made in code; a headless run makes none.

const RATE := 22050
static var _sounds := {}
static var _splinter: QuadMesh

## Plays `name` (crunch, glass, door) at `at`, on a player of its own that goes when done.
static func play(on: Node3D, name: String, db: float, pitch := 1.0) -> void:
	if DisplayServer.get_name() == "headless" or not on.is_inside_tree():
		return
	var p := AudioStreamPlayer3D.new()
	p.stream = sound(name)
	p.volume_db = db
	p.pitch_scale = pitch
	p.unit_size = 9.0
	p.max_distance = 90.0
	on.add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

static func sound(name: String) -> AudioStreamWAV:
	if not _sounds.has(name):
		_sounds[name] = _make(name)
	return _sounds[name]

static func _make(name: String) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name)
	var secs: float = {"crunch": 0.75, "glass": 0.9, "door": 0.28}[name]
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
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = RATE
	w.data = data
	return w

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
