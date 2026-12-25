extends Node3D
## The water of an open hydrant (world/hydrants.gd): out over the street in one hard arc, or,
## with a spray cap on, a wide low shower. Stands at the hydrant, +z out over the street.
##
## Cars in traffic slow for it (limit()) and what drives through comes out clean; whoever walks
## in gets wet, and the hard arc pushes them along (reach()).

const Ground := preload("res://scripts/world/ground.gd")
const NOZZLE := Vector3(0.0, 0.47, 0.17)
const G := 9.8
const JET := Vector2(9.2, 2.3)  # m/s out and up
const LANDS := 6.1  # meters out that the hard arc comes down
const CAP_LANDS := 3.4
const SLOW := 3.0  # m/s that cars go through it
const BRAKES := 2.6  # m/s2 they slow with on the way there
const SEEN := 95.0
const PATCH := Vector2(12.0, 9.5)

## The one that runs now ({} if none): at and out on the ground plane, capped. One at a time.
static var now := {}

var capped := false
var _jet: MeshInstance3D
var _drops: GPUParticles3D
var _fan: GPUParticles3D
var _splash: GPUParticles3D
var _mist: GPUParticles3D
var _patch: MeshInstance3D
var _wet: ShaderMaterial
var _sound: AudioStreamPlayer3D
var _run := false
var _amount := 0.0  # 0..1, opening and closing
var _soaked := 0.0

# ---------------------------------------------------------------- plain functions

## How fast a car at `at`, heading `way`, may go because of the water: INF where it doesn't matter.
static func limit(at: Vector2, way: Vector2) -> float:
	if now.is_empty():
		return INF
	var out: Vector2 = now.out
	if absf(way.dot(out)) > 0.6:
		return INF  # driving another street
	var to: Vector2 = now.at - at
	var beside := absf(to.dot(out))
	var ahead := to.dot(way)
	if beside > 13.0 or ahead > 30.0 or ahead < -3.5:
		return INF
	return sqrt(SLOW * SLOW + 2.0 * BRAKES * maxf(ahead - 5.0, 0.0))

## How much of the water someone at p stands in, 0..1.
static func reach(p: Vector2) -> float:
	if now.is_empty():
		return 0.0
	var out: Vector2 = now.out
	var d: Vector2 = p - now.at
	var z := d.dot(out)
	var x := absf(d.dot(Vector2(-out.y, out.x)))
	if now.capped:
		return 1.0 if z > 0.2 and z < CAP_LANDS + 0.8 and x < 0.5 + z * 0.62 else 0.0
	return 1.0 if z > 0.25 and z < LANDS + 1.3 and x < 0.4 + z * 0.13 else 0.0

## Whether a car's middle at p is in the water.
static func washes(p: Vector2) -> bool:
	if now.is_empty():
		return false
	var out: Vector2 = now.out
	var d: Vector2 = p - now.at
	return absf(d.dot(Vector2(-out.y, out.x))) < 1.6 and d.dot(out) > 0.3 and d.dot(out) < 10.5

## The arc of the hard water after t seconds, from the nozzle.
static func arc(t: float) -> Vector3:
	return NOZZLE + Vector3(0.0, JET.y * t - G * 0.5 * t * t, JET.x * t)

# ---------------------------------------------------------------- node

func _ready() -> void:
	_jet = MeshInstance3D.new()
	_jet.mesh = _tube()
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/jet.gdshader")
	_jet.material_override = m
	_show(_jet)
	_patch = MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = PATCH
	_patch.mesh = plane
	_patch.position = Vector3(0.0, -Ground.CURB + 0.018, 0.6 + PATCH.y * 0.5)
	_wet = ShaderMaterial.new()
	_wet.shader = load("res://shaders/puddle.gdshader")
	_wet.set_shader_parameter("size", PATCH)
	_patch.material_override = _wet
	_show(_patch)
	var way := Vector3(0.0, JET.y, JET.x)
	_drops = _shower(420, 0.78, NOZZLE + Vector3(0, 0, 0.1), way, 4.5, way.length() * Vector2(0.9, 1.06), Vector2(0.018, 0.42), 0.55, 1.0)
	_fan = _shower(900, 0.95, NOZZLE + Vector3(0, 0.05, 0.05), Vector3(0, 0.95, 1.0), 33.0, Vector2(3.4, 5.6), Vector2(0.017, 0.13), 0.42, 1.0)
	_splash = _shower(300, 0.5, Vector3(0, -0.04, LANDS), Vector3(0, 1.0, 0.45), 58.0, Vector2(1.2, 3.6), Vector2(0.014, 0.13), 0.6, 1.0)
	(_splash.process_material as ParticleProcessMaterial).emission_box_extents = Vector3(0.65, 0.02, 0.8)
	_mist = _shower(26, 1.5, Vector3(0, 0.15, LANDS - 0.4), Vector3(0, 0.8, 0.6), 60.0, Vector2(0.3, 1.0), Vector2(1.3, 1.3), 0.075, 0.0)
	(_mist.process_material as ParticleProcessMaterial).gravity = Vector3(0, -0.4, 0)
	(_mist.process_material as ParticleProcessMaterial).emission_box_extents = Vector3(0.8, 0.1, 1.0)
	if ResourceLoader.exists(Art.SFX + "hydrant.wav") and DisplayServer.get_name() != "headless":
		_sound = AudioStreamPlayer3D.new()
		_sound.stream = load(Art.SFX + "hydrant.wav")
		_sound.unit_size = 5.0
		_sound.max_distance = 60.0
		add_child(_sound)
	visible = false
	set_process(false)

func _show(mi: GeometryInstance3D) -> void:
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = SEEN
	add_child(mi)

func _shower(count: int, secs: float, from: Vector3, way: Vector3, spread: float, speed: Vector2, quad: Vector2, opacity: float, streak: float) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = count
	p.lifetime = secs
	p.randomness = 0.3
	p.local_coords = true
	p.position = from
	p.emitting = false
	p.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Y_TO_VELOCITY if streak > 0.5 else GPUParticles3D.TRANSFORM_ALIGN_DISABLED
	p.visibility_aabb = AABB(Vector3(-5, -2, -2), Vector3(10, 7, 12))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(0.05, 0.05, 0.05)
	pm.direction = way.normalized()
	pm.spread = spread
	pm.initial_velocity_min = speed.x
	pm.initial_velocity_max = speed.y
	pm.gravity = Vector3(0, -G, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	p.process_material = pm
	var q := QuadMesh.new()
	q.size = quad
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/drops.gdshader")
	m.set_shader_parameter("streak", streak)
	m.set_shader_parameter("opacity", opacity)
	q.material = m
	p.draw_pass_1 = q
	_show(p)
	return p

static func _tube() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var last := 0.0
	while arc(last).y > -0.05:
		last += 0.005
	const RINGS := 26
	const SIDES := 12
	for i in RINGS + 1:
		var f := float(i) / RINGS
		var at := arc(last * f)
		var fwd := Vector3(0.0, JET.y - G * last * f, JET.x).normalized()
		var up := fwd.cross(Vector3.RIGHT).normalized()
		var r := lerpf(0.055, 0.3, pow(f, 1.3))
		for k in SIDES + 1:
			var a := TAU * k / SIDES
			var n := Vector3.RIGHT * cos(a) + up * sin(a)
			st.set_normal(n)
			st.set_uv(Vector2(float(k) / SIDES, f))
			st.add_vertex(at + n * r)
	for i in RINGS:
		for k in SIDES:
			var a := i * (SIDES + 1) + k
			for v in [a, a + SIDES + 1, a + 1, a + 1, a + SIDES + 1, a + SIDES + 2]:
				st.add_index(v)
	return st.commit()

## Turns the water on here, or changes what comes out.
func open(at: Transform3D, with_cap: bool) -> void:
	global_transform = at
	capped = with_cap
	_run = true
	var out := at.basis.z
	now = {"at": Vector2(at.origin.x, at.origin.z), "out": Vector2(out.x, out.z).normalized(), "capped": capped}
	visible = true
	set_process(true)
	_drops.emitting = not capped
	_mist.emitting = not capped
	_splash.emitting = not capped
	_fan.emitting = capped
	_wet.set_shader_parameter("lands", Vector2(0.5, 0.24 if capped else 0.58))
	if _sound:
		_sound.volume_db = -9.0 if capped else -2.0
		_sound.pitch_scale = 1.25 if capped else 1.0
		if not _sound.playing:
			_sound.play()

func shut() -> void:
	_run = false
	now = {}
	for p in [_drops, _fan, _splash, _mist]:
		p.emitting = false

func running() -> bool:
	return _run

func _exit_tree() -> void:
	if _run:
		now = {}

func _process(delta: float) -> void:
	_amount = move_toward(_amount, 1.0 if _run else 0.0, delta * (1.8 if _run else 2.5))
	_soaked = move_toward(_soaked, 1.0 if _run else 0.0, delta / (4.0 if _run else 45.0))  # the street dries slowly
	_jet.visible = not capped and _amount > 0.01
	(_jet.material_override as ShaderMaterial).set_shader_parameter("strength", _amount)
	_wet.set_shader_parameter("strength", _soaked)
	if not _run:
		if _sound and _amount <= 0.0 and _sound.playing:
			_sound.stop()
		if _soaked <= 0.0:
			visible = false
			set_process(false)
