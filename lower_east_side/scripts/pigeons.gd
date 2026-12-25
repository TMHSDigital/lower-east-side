extends Node3D
## Pigeons on the sidewalks and corners near the player: a handful of flocks of 5 to
## 12 birds that walk about, bob their heads and peck. A flock scatters and flies off
## along the street, wings beating, when the player runs past or comes right up to it,
## a car drives close, a chase goes by or a crime happens nearby; a while later it
## glides down again somewhere close. Flocks left far behind are moved to a sidewalk
## near the player, out of view where it can, so the count stays bounded. Fewer and
## smaller flocks at night (day_night.gd), and none stay out in a shower (weather.gd).
## Atmosphere only: no colliders, and nothing else reads it.
##
## All the birds are one MultiMesh (one draw call); shaders/pigeon.gdshader moves the
## heads and wings from each bird's custom data. Threats are polled every CHECK seconds:
## the player's speed from how far they moved, the "traffic" and "cops" groups, and
## GameState.heat going up (a crime).

const MAX_FLOCKS := 4  # by day
const NIGHT_FLOCKS := 1  # in the dark of night
const FLOCK_MIN := 5
const FLOCK_MAX := 12
const NIGHT_FLOCK_MAX := 7  # night flocks are smaller too
const MAX_BIRDS := MAX_FLOCKS * FLOCK_MAX
const RAIN_HIDE := 0.25  # rain strength from which the flocks take cover and none land
const START_MIN := 8.0  # metres from the player for the first flocks of a run
const START_MAX := 40.0
const NEAR_MIN := 25.0  # ...and for flocks that come in later, out of view where possible
const NEAR_MAX := 50.0
const RECYCLE_DIST := 65.0  # a flock on the ground or away this far from the player moves
const SPACING := 15.0  # metres between flocks
const RADIUS := 1.8  # metres a flock spreads around its spot
const CURB := 1.6  # metres from the roadway edge to a flock's spot
const RUN_SPEED := 5.0  # m/s: faster than a walk (player.gd walks at 4.5)
const RUN_DIST := 5.0  # someone running this close scares a flock
const CLOSE_DIST := 1.3  # anyone this close does, even walking
const CAR_DIST := 4.5  # a traffic car this close does: one in the near lane, not the far one
const CHASE_DIST := 15.0  # a chase (the player or a cop, heat level 2+) this close does
const CRIME_DIST := 15.0  # heat going up (a crime) with the player this close does
const CRIME_HEAT := 0.5  # a rise in heat of at least this much is a crime
const CRIME_LINGER := 1.0  # seconds a crime keeps scaring flocks
const TELEPORT_SPEED := 40.0  # faster than this is a teleport (a respawn), not a run or a drive
const CHECK := 0.15  # seconds between looks for a threat
const MANAGE := 1.0  # seconds between counting, adding and moving flocks
const FLY_TIME := 3.0  # seconds flying away before a flock is out of sight
const SETTLE_MIN := 8.0  # seconds away before a flock comes back down
const SETTLE_MAX := 16.0
const LAND_TIME := 2.2  # seconds gliding down
const LAND_MIN := 8.0  # a flock lands this far from where it took off...
const LAND_MAX := 30.0
const LAND_CLEAR := 10.0  # ...and never this close to the player
const WALK_SPEED := 0.35
const FLAP_HZ := 7.0
const FLAP_ANGLE := 0.9  # radians each side of level
const SOUND_VOLUME := -12.0
const DayNight := preload("res://scripts/day_night.gd")
const QuietRun := preload("res://scripts/quiet_run.gd")

enum {GROUND, FLYING, AWAY, LANDING}
enum {WALK, PECK, IDLE}

var player: Node3D
var spots: Array = []  # [{p: Vector2, dir: Vector2}]: sidewalk spots, dir along the street
var open_fn := Callable()  # (Vector2) -> bool: a bird may stand there; empty = anywhere
var rng := RandomNumberGenerator.new()
var flocks: Array = []
var scatters := 0  # flocks scattered so far
var last_reason := ""  # why the last flock scattered
## While true no flock is added, moved, sent off for the night or the rain, or brought
## down again (the autotest, so nothing changes under the flock it runs through).
var hold_management := false
var dark_override := -1.0  # 0..1 for tests; below 0 follows day_night.gd
var rain_override := -1.0  # 0..1 for tests; below 0 follows weather.gd

var _mm: MultiMesh
var _buf := PackedFloat32Array()  # MAX_BIRDS x 16 floats, uploaded once a frame
var _check_t := 0.0
var _manage_t := 0.0
var _from := Vector2.INF  # the player's position at the last check
var _speed := 0.0
var _last_heat := 0.0
var _crime_at := Vector2.ZERO
var _crime_t := 0.0
var _sounds: Array[AudioStreamPlayer3D] = []

static var _flap: AudioStreamWAV

# ---------------------------------------------------------------- plain functions

## Sidewalk spots beside the street samples and at the street ends (corners), both
## sides, as [{p, dir}]. Not checked for buildings: the node does that when it uses one.
static func spots_from(street_samples: Array, sign_spots: Array) -> Array:
	var out := []
	for i in street_samples.size():
		var s: Dictionary = street_samples[i]
		if int(s.get("i", i)) % 2 == 1:
			continue  # every other sample is plenty
		var side := Vector2(-s.dir.y, s.dir.x)
		for k in [1.0, -1.0]:
			out.append({"p": s.p + side * k * (s.w * 0.5 + CURB), "dir": s.dir})
	for c in sign_spots:
		var side := Vector2(-c.dir.y, c.dir.x)
		for k in [1.0, -1.0]:
			out.append({"p": c.p - c.dir * 2.0 + side * k * (c.w * 0.5 + CURB + 0.4), "dir": c.dir})
	return out

## Spots along the riverside walk's clear stretches (city_builder.gd's promenade), about 16 m apart.
static func spots_along(lines: Array) -> Array:
	var out := []
	for line in lines:
		for i in range(1, line.size() - 1, 4):
			out.append({"p": line[i], "dir": (line[i + 1] - line[i]).normalized()})
	return out

## How many flocks there should be for darkness d (0 day, 1 night) and rain r.
static func wanted_flocks(d: float, r: float) -> int:
	if r >= RAIN_HIDE:
		return 0
	return roundi(lerpf(MAX_FLOCKS, NIGHT_FLOCKS, clampf(d, 0.0, 1.0)))

## A flock's size: 5 to 12 birds by day, fewer as the night comes on.
static func flock_size(r: RandomNumberGenerator, d: float) -> int:
	return r.randi_range(FLOCK_MIN, roundi(lerpf(FLOCK_MAX, NIGHT_FLOCK_MAX, clampf(d, 0.0, 1.0))))

## Why a flock at center takes off, or "" if nothing scares it. cars, chase and crime
## are Vector2 positions: traffic cars, the chased player and the cops, a crime.
static func scare_reason(center: Vector2, player_xz: Vector2, speed: float, cars: Array, chase: Array, crime: Array) -> String:
	var pd := center.distance_to(player_xz)
	if pd <= CLOSE_DIST:
		return "close"
	if pd <= RUN_DIST and speed >= RUN_SPEED:
		return "run"
	for c: Vector2 in cars:
		if center.distance_to(c) <= CAR_DIST:
			return "car"
	for c: Vector2 in chase:
		if center.distance_to(c) <= CHASE_DIST:
			return "chase"
	for c: Vector2 in crime:
		if center.distance_to(c) <= CRIME_DIST:
			return "crime"
	return ""

## Whether a flock this far from the player should move nearer.
static func needs_recycle(center: Vector2, player_xz: Vector2) -> bool:
	return center.distance_to(player_xz) > RECYCLE_DIST

## Indices into spots_ that lie min_d..max_d from from and SPACING clear of avoid,
## shuffled; those out of view (against view_dir, if given) come first.
static func spot_choices(spots_: Array, from: Vector2, r: RandomNumberGenerator, min_d: float, max_d: float,
		avoid: Array, view_dir := Vector2.ZERO) -> Array:
	var behind := []
	var ahead := []
	for i in spots_.size():
		var p: Vector2 = spots_[i].p
		var d := p.distance_to(from)
		if d < min_d or d > max_d:
			continue
		var clear := true
		for a: Vector2 in avoid:
			if p.distance_to(a) < SPACING:
				clear = false
				break
		if not clear:
			continue
		if view_dir != Vector2.ZERO and (p - from).normalized().dot(view_dir) > 0.3:
			ahead.append(i)
		else:
			behind.append(i)
	_shuffle(behind, r)
	_shuffle(ahead, r)
	return behind + ahead

static func _shuffle(a: Array, r: RandomNumberGenerator) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := r.randi_range(0, i)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp

## The bird: a low-poly pigeon about 30 cm long, facing +Z, with its parts in UV.x
## for the shader and its colours in the vertices.
static func bird_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grey := Color(0.4, 0.42, 0.48)
	var dark := Color(0.19, 0.2, 0.24)
	_blob(st, Vector3(0, 0.13, -0.01), Vector3(0.075, 0.068, 0.13), grey, 0.0, -0.25)  # body, tail end lower
	_blob(st, Vector3(0, 0.18, 0.07), Vector3(0.05, 0.05, 0.05), Color(0.22, 0.34, 0.3), 1.0)  # neck, a green sheen
	_blob(st, Vector3(0, 0.215, 0.095), Vector3(0.04, 0.043, 0.046), dark, 1.0)  # head
	var beak := Color(0.18, 0.16, 0.15)
	var tip := Vector3(0, 0.205, 0.165)
	var b := [Vector3(-0.01, 0.21, 0.13), Vector3(0.01, 0.21, 0.13), Vector3(0, 0.225, 0.13)]
	for i in 3:
		_tri(st, [b[i], b[(i + 1) % 3], tip], [beak, beak, beak], 1.0)
	# Tail fan and legs.
	_tri(st, [Vector3(-0.035, 0.11, -0.11), Vector3(0.035, 0.11, -0.11), Vector3(0.045, 0.085, -0.21)], [dark, dark, dark], 0.0)
	_tri(st, [Vector3(-0.035, 0.11, -0.11), Vector3(0.045, 0.085, -0.21), Vector3(-0.045, 0.085, -0.21)], [dark, dark, dark], 0.0)
	var leg := Color(0.72, 0.32, 0.3)
	for x in [-0.025, 0.025]:
		_quad(st, Vector3(x - 0.008, 0.0, 0.01), Vector3(x + 0.008, 0.0, 0.01), Vector3(x + 0.006, 0.075, 0.0), Vector3(x - 0.006, 0.075, 0.0), leg, 0.0)
	# Wings, spread flat; the shader folds them. Lighter at the shoulder, dark at the tips.
	for side in [-1.0, 1.0]:
		var part := 3.0 if side > 0.0 else 2.0
		var w := [Vector3(0.05 * side, 0.16, 0.05), Vector3(0.05 * side, 0.16, -0.09),
			Vector3(0.27 * side, 0.16, -0.07), Vector3(0.2 * side, 0.16, 0.03)]
		var c := [grey, grey, dark, grey.lerp(dark, 0.5)]
		_tri(st, [w[0], w[1], w[2]], [c[0], c[1], c[2]], part)
		_tri(st, [w[0], w[2], w[3]], [c[0], c[2], c[3]], part)
	st.generate_normals()
	return st.commit()

static func _tri(st: SurfaceTool, v: Array, c: Array, part: float) -> void:
	for i in 3:
		st.set_color(c[i])
		st.set_uv(Vector2(part, 0.0))
		st.add_vertex(v[i])

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, part: float) -> void:
	_tri(st, [a, b, c], [col, col, col], part)
	_tri(st, [a, c, d], [col, col, col], part)

## A low-poly ellipsoid; droop shears it so the back (-z) end sits lower.
static func _blob(st: SurfaceTool, c: Vector3, r: Vector3, col: Color, part: float, droop := 0.0) -> void:
	const RINGS := 4
	const SEGS := 6
	var pt := func(i: int, j: int) -> Vector3:
		var lat := PI * i / RINGS - PI / 2.0
		var lon := TAU * j / SEGS
		var v := Vector3(cos(lat) * sin(lon) * r.x, sin(lat) * r.y, cos(lat) * cos(lon) * r.z)
		v.y -= v.z * droop
		return c + v
	for i in RINGS:
		for j in SEGS:
			var a: Vector3 = pt.call(i, j)
			var b: Vector3 = pt.call(i, j + 1)
			var d: Vector3 = pt.call(i + 1, j)
			var e: Vector3 = pt.call(i + 1, j + 1)
			_tri(st, [a, d, b], [col, col, col], part)
			_tri(st, [b, d, e], [col, col, col], part)

## A soft run of wing claps, made once: short low-passed noise bursts that slow and fade.
static func flap_stream() -> AudioStreamWAV:
	if _flap == null:
		const RATE := 22050
		var r := RandomNumberGenerator.new()
		r.seed = 7
		var n := int(0.9 * RATE)
		var data := PackedByteArray()
		data.resize(n * 2)
		var lo := 0.0
		for i in n:
			var t := float(i) / RATE
			var env := 0.0
			for k in 8:
				var at := k * 0.085 + k * k * 0.004
				var into := t - at
				if into >= 0.0 and into < 0.08:
					env = maxf(env, minf(1.0, into / 0.004) * exp(-into * 55.0) * (1.0 - k * 0.1))
			lo += (r.randf_range(-1.0, 1.0) - lo) * 0.25
			data.encode_s16(i * 2, int(clampf(lo * env * 1.6, -1.0, 1.0) * 32000.0))
		_flap = AudioStreamWAV.new()
		_flap.format = AudioStreamWAV.FORMAT_16_BITS
		_flap.mix_rate = RATE
		_flap.stereo = false
		_flap.data = data
	return _flap

# ---------------------------------------------------------------- node

func _ready() -> void:
	name = "Pigeons"
	add_to_group("pigeons")
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = bird_mesh()
	_mm.instance_count = MAX_BIRDS
	_mm.visible_instance_count = 0
	_buf.resize(MAX_BIRDS * 16)
	var mi := MultiMeshInstance3D.new()
	mi.name = "Birds"
	mi.multimesh = _mm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/pigeon.gdshader")
	mi.material_override = mat
	add_child(mi)
	_last_heat = GameState.heat
	_check_t = rng.randf() * CHECK

## Places the first flocks of the run around the player.
func start() -> void:
	for i in wanted_flocks(_darkness(), _rain()):
		_add_flock(START_MIN, START_MAX, Vector2.ZERO)
	print("PIGEONS flocks=%d birds=%d spots=%d" % [flocks.size(), bird_count(), spots.size()])

func _process(delta: float) -> void:
	step(delta)

## One frame of every flock; the tests call it directly.
func step(delta: float) -> void:
	if player == null:
		return
	var pxz := _xz(player.global_position)
	_check_t -= delta
	if _check_t <= 0.0:
		_check_threats(pxz, CHECK - _check_t)
		_check_t = CHECK
	_manage_t -= delta
	if _manage_t <= 0.0 and not hold_management:
		_manage_t = MANAGE
		_manage(pxz)
	for f in flocks.duplicate():
		match f.state:
			GROUND:
				_ground(f, delta)
			FLYING:
				_fly(f, delta)
			AWAY:
				if not hold_management:
					_away(f, delta, pxz)
			LANDING:
				_land(f, delta)
	_update_mesh()

func bird_count() -> int:
	var n := 0
	for f in flocks:
		n += f.birds.size()
	return n

## Flocks whose spot is within dist of xz.
func flocks_near(xz: Vector2, dist: float) -> Array:
	return flocks.filter(func(f): return f.c.distance_to(xz) <= dist)

## Drops every flock and places new ones around the player now (the autotest).
func respawn() -> void:
	flocks.clear()
	_last_heat = GameState.heat
	_crime_t = 0.0
	start()

func _darkness() -> float:
	if dark_override >= 0.0:
		return dark_override
	return DayNight.darkness(GameState.elapsed)

func _rain() -> float:
	if rain_override >= 0.0:
		return rain_override
	var w: Node = get_tree().get_first_node_in_group("weather") if is_inside_tree() else null
	if w == null or not "rain" in w:
		return 0.0
	# A held shower (--rain) counts from the start, before weather.gd's first frame sets `rain`.
	return maxf(float(w.rain), float(w.forced) if "forced" in w else 0.0)

static func _xz(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

func _view_dir() -> Vector2:
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return Vector2.ZERO
	var f := -cam.global_transform.basis.z
	return Vector2(f.x, f.z).normalized()

func _ok(p: Vector2) -> bool:
	return open_fn.is_null() or open_fn.call(p)

# ---------------------------------------------------------------- threats

## The point on the player's path since the last look, a to b, that came closest to c.
## Threats are looked for every CHECK seconds; at a low frame rate a sprinting player
## covers a couple of metres between looks and could pass right through a flock
## unseen, so the flock judges the whole stretch, not just where the player ended up.
static func swept_point(a: Vector2, b: Vector2, c: Vector2) -> Vector2:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 < 1e-6:
		return b
	return a + ab * clampf((c - a).dot(ab) / len2, 0.0, 1.0)

func _check_threats(pxz: Vector2, dt: float) -> void:
	var prev := _from
	_speed = 0.0
	if _from != Vector2.INF and dt > 0.0:
		_speed = pxz.distance_to(_from) / dt
		if _speed > TELEPORT_SPEED:
			_speed = 0.0
	_from = pxz
	var heat: float = GameState.heat
	if heat >= _last_heat + CRIME_HEAT:
		_crime_at = pxz
		_crime_t = CRIME_LINGER
	_last_heat = heat
	_crime_t -= dt
	var cars := []
	var chase := []
	var crime := [_crime_at] if _crime_t > 0.0 else []
	if is_inside_tree():
		for c in get_tree().get_nodes_in_group("traffic"):
			cars.append(_xz(c.global_position))
		var cops := get_tree().get_nodes_in_group("cops")
		if GameState.heat_level() >= 2 and not cops.is_empty():
			chase.append(pxz)
			for c in cops:
				chase.append(_xz(c.global_position))
	for f in flocks:
		if f.state != GROUND and f.state != LANDING:
			continue
		# Along the path walked since the last look (not across a teleport).
		var at := swept_point(prev, pxz, f.c) if prev != Vector2.INF and _speed > 0.0 else pxz
		var why := scare_reason(f.c, at, _speed, cars, chase, crime)
		if why != "":
			var from := pxz
			if why == "car":
				from = _nearest(cars, f.c)
			elif why == "chase":
				from = _nearest(chase, f.c)
			scatter(f, from, why)

static func _nearest(points: Array, to: Vector2) -> Vector2:
	var best: Vector2 = points[0]
	for p: Vector2 in points:
		if p.distance_to(to) < best.distance_to(to):
			best = p
	return best

## A gunshot at `at`: every flock on the ground within `dist` metres takes off, away
## from it. street_rules.gd calls this through the "pigeons" group.
func hear_gunshot(at: Vector3, dist: float) -> void:
	var from := _xz(at)
	for f in flocks:
		if (f.state == GROUND or f.state == LANDING) and f.c.distance_to(from) <= dist:
			scatter(f, from, "gunshot")

## Sends a flock flying off along its street, away from `from`. One that leaves goes
## for good (the night or the rain) instead of landing again.
func scatter(f: Dictionary, from: Vector2, reason: String, leave := false) -> void:
	if f.state == FLYING or f.state == AWAY:
		return
	scatters += 1
	last_reason = reason
	f.state = FLYING
	f.t = 0.0
	f.leave = f.leave or leave
	var along: Vector2 = f.dir
	var away: Vector2 = f.c - from
	var sgn := 1.0
	if away.length() < 0.1:
		sgn = 1.0 if rng.randf() < 0.5 else -1.0
	elif along.dot(away) < 0.0:
		sgn = -1.0
	f.sgn = sgn
	var across := Vector2(-along.y, along.x)
	for b in f.birds:
		var h: Vector2 = along * sgn * rng.randf_range(3.5, 5.5) + across * rng.randf_range(-1.2, 1.2)
		b.v = Vector3(h.x, rng.randf_range(2.6, 4.0), h.y)
		b.t = -rng.randf_range(0.0, 0.3)  # not all at once
	_play_flap(f.c)

func _play_flap(at: Vector2) -> void:
	# Headless and quiet (test, screenshot, benchmark) runs make no sound at all.
	if DisplayServer.get_name() == "headless" or QuietRun.active or not is_inside_tree():
		return
	var p: AudioStreamPlayer3D = null
	for s in _sounds:
		if not s.playing:
			p = s
			break
	if p == null:
		if _sounds.size() >= 2:
			return
		p = AudioStreamPlayer3D.new()
		p.stream = flap_stream()
		p.volume_db = SOUND_VOLUME
		p.unit_size = 4.0
		p.max_distance = 40.0
		add_child(p)
		_sounds.append(p)
	p.pitch_scale = rng.randf_range(0.9, 1.15)
	p.global_position = Vector3(at.x, 0.3, at.y)
	p.play()

# ---------------------------------------------------------------- flocks

## Keeps the number of flocks right for the hour and the weather, and moves flocks
## left far behind to a sidewalk near the player.
func _manage(pxz: Vector2) -> void:
	var want := wanted_flocks(_darkness(), _rain())
	var staying := flocks.filter(func(f): return not f.leave)
	if staying.size() > want:
		# The farthest flock goes: it flies off if it is down, or just doesn't come back.
		staying.sort_custom(func(a, b): return a.c.distance_to(pxz) > b.c.distance_to(pxz))
		var f: Dictionary = staying[0]
		if f.state == AWAY:
			flocks.erase(f)
		else:
			f.leave = true
			scatter(f, f.c, "rain" if _rain() >= RAIN_HIDE else "night", true)
		return
	for f in flocks:
		if (f.state == GROUND or f.state == AWAY) and not f.leave and needs_recycle(f.c, pxz):
			flocks.erase(f)
			_add_flock(NEAR_MIN, NEAR_MAX, _view_dir())
			return  # one a second is plenty
	if staying.size() < want:
		_add_flock(NEAR_MIN, NEAR_MAX, _view_dir())

func _avoid(skip: Dictionary = {}) -> Array:
	var out := []
	for f in flocks:
		if f != skip:
			out.append(f.c)
	return out

## A new flock on the ground at a spot min_d..max_d from the player. Returns it, or {}.
func _add_flock(min_d: float, max_d: float, view_dir: Vector2) -> Dictionary:
	var n := flock_size(rng, _darkness())
	if bird_count() + n > MAX_BIRDS:
		return {}
	var spot := _find_spot(_xz(player.global_position), min_d, max_d, _avoid(), view_dir)
	if spot.is_empty():
		return {}
	var f := {"c": spot.p, "dir": spot.dir, "state": GROUND, "t": 0.0, "leave": false, "sgn": 1.0,
		"points": _wander_points(spot.p), "birds": []}
	for i in n:
		var at := _wander_goal(f)
		f.birds.append({"p": Vector3(at.x, 0.0, at.y), "yaw": rng.randf() * TAU, "v": Vector3.ZERO,
			"mode": IDLE, "t": rng.randf_range(0.0, 1.5), "goal": at, "phase": rng.randf() * TAU,
			"head": 0.0, "wing": 0.0, "open": 0.0, "pitch": 0.0, "s": rng.randf_range(0.9, 1.1),
			"shade": rng.randf_range(0.7, 1.1), "from": Vector3.ZERO, "to": Vector3.ZERO})
	flocks.append(f)
	return f

## A usable spot ({p, dir}) min_d..max_d from `from`, or {}.
func _find_spot(from: Vector2, min_d: float, max_d: float, avoid: Array, view_dir: Vector2) -> Dictionary:
	var tries := 0
	for i in spot_choices(spots, from, rng, min_d, max_d, avoid, view_dir):
		if _ok(spots[i].p):
			return spots[i]
		tries += 1
		if tries >= 24:
			break
	return {}

## A few points around a spot the birds may walk to: the spot itself and the open
## ones of six around it.
func _wander_points(c: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array([c])
	for i in 6:
		var p := c + Vector2.RIGHT.rotated(TAU * i / 6.0 + rng.randf() * 0.5) * RADIUS
		if _ok(p):
			pts.append(p)
	return pts

func _wander_goal(f: Dictionary) -> Vector2:
	var pts: PackedVector2Array = f.points
	var a := pts[rng.randi() % pts.size()]
	return f.c.lerp(a, rng.randf_range(0.2, 1.0)) + Vector2(rng.randf_range(-0.3, 0.3), rng.randf_range(-0.3, 0.3))

# ---------------------------------------------------------------- birds

func _ground(f: Dictionary, delta: float) -> void:
	for b in f.birds:
		b.t -= delta
		match b.mode:
			WALK:
				var to: Vector2 = b.goal - Vector2(b.p.x, b.p.z)
				if to.length() < 0.05:
					b.t = 0.0
				else:
					var stepv := to.limit_length(WALK_SPEED * delta)
					b.p += Vector3(stepv.x, 0.0, stepv.y)
					b.yaw = lerp_angle(b.yaw, atan2(to.x, to.y), minf(1.0, 8.0 * delta))
					b.phase += delta * 9.0
					b.head = sin(b.phase) * 0.25
			PECK:
				b.phase += delta * 12.0
				b.head = clampf(sin(b.phase) * 1.4, 0.0, 1.0)
			IDLE:
				b.head = lerpf(b.head, 0.0, minf(1.0, 6.0 * delta))
		b.pitch = b.head * 0.35 if b.head > 0.0 else 0.0
		if b.t <= 0.0:
			var roll := rng.randf()
			if roll < 0.5:
				b.mode = WALK
				b.goal = _wander_goal(f)
				b.t = 6.0
			elif roll < 0.8:
				b.mode = PECK
				b.t = rng.randf_range(1.0, 3.0)
			else:
				b.mode = IDLE
				b.t = rng.randf_range(0.5, 2.0)

func _fly(f: Dictionary, delta: float) -> void:
	f.t += delta
	for b in f.birds:
		if b.t < 0.0:
			b.t += delta
			b.head = -0.3  # head up, about to go
			continue
		b.t += delta
		b.p += b.v * delta
		b.v.y = move_toward(b.v.y, 1.5, delta * 1.5)
		b.yaw = lerp_angle(b.yaw, atan2(b.v.x, b.v.z), minf(1.0, 10.0 * delta))
		b.pitch = -0.35
		b.head = -0.2
		b.open = minf(1.0, b.open + delta * 8.0)
		b.phase += delta * FLAP_HZ * TAU
		b.wing = sin(b.phase) * FLAP_ANGLE
	if f.t >= FLY_TIME:
		if f.leave:
			flocks.erase(f)
		else:
			f.state = AWAY
			f.t = rng.randf_range(SETTLE_MIN, SETTLE_MAX)

func _away(f: Dictionary, delta: float, pxz: Vector2) -> void:
	f.t -= delta
	if f.t > 0.0:
		return
	if _rain() >= RAIN_HIDE:
		f.t = 2.0  # wait the shower out
		return
	var from: Vector2 = f.c
	var spot := {}
	for i in spot_choices(spots, from, rng, LAND_MIN, LAND_MAX, _avoid(f)):
		if spots[i].p.distance_to(pxz) >= LAND_CLEAR and _ok(spots[i].p):
			spot = spots[i]
			break
	if spot.is_empty():
		f.t = 2.0
		return
	f.c = spot.p
	f.dir = spot.dir
	f.points = _wander_points(spot.p)
	f.state = LANDING
	f.t = 0.0
	var back: Vector2 = -spot.dir * f.sgn
	for b in f.birds:
		var at := _wander_goal(f)
		b.to = Vector3(at.x, 0.0, at.y)
		var off := back * rng.randf_range(9.0, 13.0) + Vector2(rng.randf_range(-1.5, 1.5), rng.randf_range(-1.5, 1.5))
		b.from = b.to + Vector3(off.x, rng.randf_range(7.0, 10.0), off.y)
		b.p = b.from
		b.t = rng.randf_range(0.0, 0.4)  # a little apart
		b.yaw = atan2(-off.x, -off.y)

func _land(f: Dictionary, delta: float) -> void:
	f.t += delta
	for b in f.birds:
		var k := clampf((f.t - b.t) / LAND_TIME, 0.0, 1.0)
		var e := 1.0 - (1.0 - k) * (1.0 - k)  # quick at first, slowing to touch down
		b.p = b.from.lerp(b.to, e)
		b.pitch = lerpf(0.15, -0.4, smoothstep(0.6, 1.0, k))  # flare to land
		b.phase += delta * FLAP_HZ * TAU * (0.5 if k < 0.6 else 1.0)
		b.wing = sin(b.phase) * FLAP_ANGLE * (0.4 if k < 0.6 else 1.0)
		b.open = 1.0 - smoothstep(0.92, 1.0, k)
		b.head = -0.2
	if f.t >= LAND_TIME + 0.6:
		f.state = GROUND
		for b in f.birds:
			b.p = b.to
			b.open = 0.0
			b.pitch = 0.0
			b.mode = IDLE
			b.t = rng.randf_range(0.2, 1.0)

## Writes every bird drawn this frame into the MultiMesh in one upload: per bird a
## 3x4 transform (rows) and its custom data, 16 floats.
func _update_mesh() -> void:
	if _mm == null:
		return
	var i := 0
	for f in flocks:
		if f.state == AWAY:
			continue
		for b in f.birds:
			if i >= MAX_BIRDS:
				break
			var sy := sin(b.yaw)
			var cy := cos(b.yaw)
			var sp := sin(b.pitch)
			var cp := cos(b.pitch)
			var s: float = b.s
			var p: Vector3 = b.p
			var k := i * 16
			# The basis is the yaw turn after the pitch: columns x (cy, 0, -sy),
			# y (sp sy, cp, sp cy), z (cp sy, -sp, cp cy), scaled by s.
			_buf[k] = cy * s
			_buf[k + 1] = sp * sy * s
			_buf[k + 2] = cp * sy * s
			_buf[k + 3] = p.x
			_buf[k + 4] = 0.0
			_buf[k + 5] = cp * s
			_buf[k + 6] = -sp * s
			_buf[k + 7] = p.y
			_buf[k + 8] = -sy * s
			_buf[k + 9] = sp * cy * s
			_buf[k + 10] = cp * cy * s
			_buf[k + 11] = p.z
			_buf[k + 12] = b.head
			_buf[k + 13] = b.wing
			_buf[k + 14] = b.open
			_buf[k + 15] = b.shade
			i += 1
	if i > 0 or _mm.visible_instance_count > 0:
		RenderingServer.multimesh_set_buffer(_mm.get_rid(), _buf)
	_mm.visible_instance_count = i

## How many birds are drawn this frame.
func drawn() -> int:
	return _mm.visible_instance_count if _mm else 0
