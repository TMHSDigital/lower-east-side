extends AnimatableBody3D
## A car driving the street network: follows one street polyline in its right-hand lane,
## turns onto another street at a corner (U-turns at a dead end), slows for the player
## and for the car ahead. Its brake lights come on as it slows or waits, an amber
## blinker shows the side it is about to turn to, and it honks at the player for
## standing in its way (and, now and then, at a jam ahead). A car left standing in
## its lane (vehicles/drivable_car.gd) holds it up a moment, then it swerves round it.
## Stopped or crawling, it can be carjacked (vehicles/enter_exit.gd): the driver runs
## and the car re-enters traffic far from the player.
## The map is far bigger than the few cars can fill, so one the player has left behind goes on
## from a street near them, where they can't see it turn up (can_recycle, recycle_spot).

const StreetLights := preload("res://scripts/street_lights.gd")
const Outline := preload("res://scripts/world/outline.gd")
const TrafficNet := preload("res://scripts/traffic_net.gd")
const Placement := preload("res://scripts/placement.gd")
const Perception := preload("res://scripts/npc/perception.gd")
const Pursuit := preload("res://scripts/vehicles/pursuit.gd")
const LENGTH := 4.4
const CRUISE := 8.5  # m/s, about 19 mph: side-street traffic
const FAST := 16.0  # on the FDR Drive
const LOOKAHEAD := 9.0  # metres it looks for something in its way; further the faster it goes (look_ahead)
const OVER := 3.0  # metres up from which someone is over the road, on a footbridge, not on it
const BEAM := 8.0  # how far ahead the headlights light the road

# Turn signals: the blinker comes on this far before the corner (about 2 s at cruise),
# and the car eases down to TURN_SPEED for the last stretch before it turns.
const SIGNAL_LEAD := 17.0
const SLOW_LEAD := 9.0
const TURN_SPEED := 5.0
const BLINK := 0.7  # seconds for one on-off flash
const STRAIGHT := 0.9  # cos of the angle under which a change of street is not a turn
const BRAKE_HOLD := 0.4  # seconds the brake lights stay on after the car stops slowing

# The horn. Waiting for the player: a short double beep after HONK_DELAY, again every
# HONK_GAP while they stay put, and from the second time on a long blast with a longer
# cooldown. Stuck behind other traffic: after STUCK_HONK, a STUCK_CHANCE of a double
# beep, tried again every STUCK_RETRY.
const HONK_DELAY := 1.0
const HONK_GAP := 4.0
const LONG_COOLDOWN := 8.0
const STUCK_HONK := 6.0
const STUCK_RETRY := 10.0
const STUCK_CHANCE := 0.3
const HELD_SPEED := 2.0  # m/s: slower than this and the car counts as held up
const SWERVE := 2.6  # metres the car moves over to pass a car left in its lane
const SWERVE_WAIT := 1.0  # seconds held up by a standing car before it swerves
const SWERVE_RATE := 1.5  # metres a second sideways while swerving
const SWERVE_PAST := 14.0  # metres driven moved over before moving back
# Two cars face to face in each other's way, as where a ramp comes down onto a street: each
# goes over until there is room to pass. They start early enough not to end up nose to nose.
const MEET := 2.3  # metres between the lines of two cars that pass each other
const MEET_REACH := 16.0  # how far ahead one coming the other way is looked for, at least
const MEET_CRAWL := 2.5  # m/s while there isn't room yet
const MEET_STOP := 7.0  # and this near, it stops
const MEET_ASIDE := 2.8  # metres it goes over at most
const CROSS_WAIT := 1.5  # seconds two cars at a corner each stand waiting for the other before one goes
const PLAYER_WAIT := 6.0  # seconds it stands for the player's car, honking, before it looks for a way past
const CREEP := 1.2  # metres of its way it has to have clear for that
const RESPAWN_AWAY := 120.0  # a carjacked car comes back at least this far from the player...
const RESPAWN_REACH := 450.0  # ...and at most this far, if there is a street that near
const RECYCLE_DIST := 220.0  # a car further from the player than this goes on from a street near them:
const RECYCLE_NEAR := 90.0  # at least this far off...
const RECYCLE_FAR := 200.0  # ...and at most this
const RECYCLE_CHECK := 0.5  # seconds between looks at how far off the player is, and between tries
const RECYCLE_AHEAD := 6  # spots tried ahead of a moving player...
const RECYCLE_TRIES := 10  # ...and in all, before it waits for the next try
const RECYCLE_ROOM := 5.0  # metres free before and behind it there
const MOVING := 2.0  # m/s from which the player is going somewhere
const VIEW_SLACK := 10.0  # degrees past the edge of the picture that still count as in view
enum { HONK_NONE, HONK_DOUBLE, HONK_LONG }
enum { BLOCK_NONE, BLOCK_PLAYER, BLOCK_TRAFFIC, BLOCK_PARKED }
const HORN_RATE := 22050

## How far ahead a car at `speed` looks: far enough to stop short of what it sees.
static func look_ahead(speed: float) -> float:
	return maxf(LOOKAHEAD, LENGTH + 2.0 + speed * speed / 28.0)

## Whether a car may drive a street of the network in this direction (1 along its points).
static func allows(st: Dictionary, dir: int) -> bool:
	return dir == 1 or not st.get("oneway", false)

## How lit the car lights are, 0 by day to 1 at night. day_night.gd sets it through lights_on().
static var lit := 0.0
## Headlights, tail lights, beam on the road, brake lights, blinkers: shared by every car.
static var _light_mats := []
static var _horns := {}  # HONK_DOUBLE / HONK_LONG -> AudioStreamWAV, made once

## Sets every car's headlights and tail lights, from 0 (day, off) to 1 (night).
static func lights_on(d: float) -> void:
	if (d > 0.01) != (lit > 0.01):
		# Switch the car lights on or off: by day they draw nothing at all.
		var tree := Engine.get_main_loop() as SceneTree
		if tree:
			for c in tree.get_nodes_in_group("traffic"):
				if c.light_mesh:
					c.light_mesh.visible = d > 0.01
					c._show_brakes()
	lit = d
	var m := light_materials()
	m[0].emission_energy_multiplier = 4.0 * d
	m[1].emission_energy_multiplier = 3.0 * d
	m[2].albedo_color = Color(0.6 * d, 0.55 * d, 0.45 * d)  # additive: alpha stays 1
	# Brake lights and blinkers show by day too: a little glow then, a clear one at night.
	m[3].emission_energy_multiplier = 1.5 + 6.5 * d
	m[4].emission_energy_multiplier = 3.0 + 4.0 * d

static func light_materials() -> Array:
	if _light_mats.is_empty():
		for c in [Color(1.0, 0.95, 0.82), Color(1.0, 0.08, 0.04)]:
			var m := StandardMaterial3D.new()
			m.albedo_color = c * 0.5
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 0.0
			_light_mats.append(m)
		var beam := StandardMaterial3D.new()
		beam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		beam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		beam.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		beam.cull_mode = BaseMaterial3D.CULL_DISABLED
		beam.albedo_texture = StreetLights.radial_glow(Vector2(0.5, 0.0), Vector2(0.5, 1.0))
		beam.albedo_color = Color.BLACK
		_light_mats.append(beam)
		for c in [Color(1.0, 0.05, 0.03), Color(1.0, 0.5, 0.05)]:  # brake red, blinker amber
			var m := StandardMaterial3D.new()
			m.albedo_color = c * 0.7
			m.emission_enabled = true
			m.emission = c
			m.emission_energy_multiplier = 1.5
			_light_mats.append(m)
	return _light_mats

# ---------------------------------------------------------------- plain functions

## Whether the brake lights show: while the car slows, and while it waits at a stop.
static func brake_lit(target: float, speed: float) -> bool:
	return target < speed - 0.05 or (target <= 0.0 and speed < 0.5)

## Which way a change of heading turns: -1 left, 1 right, 0 straight on. Headings are
## on the map (x, z); the car drives on the right, where right is (-fwd.y, fwd.x).
static func turn_side(heading: Vector2, next: Vector2) -> int:
	heading = heading.normalized()
	next = next.normalized()
	if heading.dot(next) > STRAIGHT:
		return 0
	return 1 if next.dot(Vector2(-heading.y, heading.x)) > 0.0 else -1

## Whether a blinker on for `t` seconds is lit right now: it starts lit.
static func blink_on(t: float) -> bool:
	return fmod(t, BLINK) < BLINK * 0.55

## True if p (on the map) is on the roadway of one of streets ([{pts, w}]), not on a
## sidewalk. Straight ahead of a car's lane can be the far sidewalk of a T-junction,
## or the sidewalk itself on a narrow street; a player standing there isn't in the way.
static func on_roadway(p: Vector2, streets: Array) -> bool:
	for st in streets:
		var pts: PackedVector2Array = st.pts
		var hw: float = st.w * 0.5
		for i in pts.size() - 1:
			if Geometry2D.get_closest_point_to_segment(p, pts[i], pts[i + 1]).distance_to(p) <= hw:
				return true
	return false

## One step of a car's horn. `s` holds its state between calls (start with {}),
## `blocker` is BLOCK_NONE, BLOCK_PLAYER or BLOCK_TRAFFIC, `roll` a random 0..1 for the
## rare honk at a jam. Returns HONK_NONE, HONK_DOUBLE or HONK_LONG.
static func horn_step(s: Dictionary, blocker: int, speed: float, delta: float, roll: float) -> int:
	s.cool = maxf(0.0, s.get("cool", 0.0) - delta)
	if blocker == BLOCK_NONE or speed >= HELD_SPEED:
		s.hold = 0.0
		s.honks = 0
		s.retry = STUCK_HONK
		return HONK_NONE
	s.hold = s.get("hold", 0.0) + delta
	if blocker == BLOCK_PLAYER:
		if s.hold < HONK_DELAY or s.cool > 0.0:
			return HONK_NONE
		s.honks = s.get("honks", 0) + 1
		if s.honks >= 2:
			s.cool = LONG_COOLDOWN
			return HONK_LONG
		s.cool = HONK_GAP
		return HONK_DOUBLE
	if s.hold < s.get("retry", STUCK_HONK):
		return HONK_NONE
	s.retry = s.hold + STUCK_RETRY
	if roll >= STUCK_CHANCE or s.cool > 0.0:
		return HONK_NONE
	s.cool = HONK_GAP * 2.0
	return HONK_DOUBLE

## The horn sound for HONK_DOUBLE (beep-beep) or HONK_LONG, made from two detuned
## square-ish tones like a car's twin horn. Made once and shared.
static func horn_stream(kind: int) -> AudioStreamWAV:
	if not _horns.has(kind):
		var beeps := [[0.0, 0.12], [0.19, 0.2]] if kind == HONK_DOUBLE else [[0.0, 0.75]]
		var end_s: float = beeps[-1][0] + beeps[-1][1]
		var n := int(end_s * HORN_RATE) + 1
		var data := PackedByteArray()
		data.resize(n * 2)
		for i in n:
			var t := float(i) / HORN_RATE
			var env := 0.0
			for b in beeps:
				var into: float = t - b[0]
				if into >= 0.0 and into <= b[1]:
					env = minf(1.0, minf(into / 0.008, (b[1] - into) / 0.025))
			var v := 0.0
			if env > 0.0:
				v = tanh(3.0 * sin(TAU * 415.0 * t)) + tanh(3.0 * sin(TAU * 522.0 * t))
				v *= 0.33 * env
			data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 32000.0))
		var w := AudioStreamWAV.new()
		w.format = AudioStreamWAV.FORMAT_16_BITS
		w.mix_rate = HORN_RATE
		w.stereo = false
		w.data = data
		_horns[kind] = w
	return _horns[kind]

# ---------------------------------------------------------------- node

var path: PackedVector2Array  # street centreline
var half_width := 5.0
var cruise := CRUISE  # m/s the car drives at on an open street (a patrol car on a chase goes faster)
var accel := 3.0  # m/s² it picks up speed at (a patrol car on a chase, harder)
var _seg := 0
var _t := 0.0  # metres along the current segment
var _dir := 1  # 1 = forwards along path, -1 = backwards
var _speed := 0.0
var _engine: AudioStreamPlayer3D
var player: Node3D
var bounds := PackedVector2Array()  # turn around when leaving this (world/outline.gd); empty for no edge
## Every drivable street, for turning at corners: [{pts, w}], and what city_builder.gd's
## traffic_paths say about each: oneway, fast, foot, and a `speed` limit if it has its own.
var network: Array = []:
	set(value):
		network = value
		_net = TrafficNet.of(value)
var _net: TrafficNet = TrafficNet.of([])
var places: Placement = null  # what is built where, for a spot to go on from; null without a city
var street := {}  # the one the car is on
var light_mesh: MeshInstance3D  # headlights, tail lights and their beam, shown only after dark
var brake_mesh: MeshInstance3D  # brake lights by day; after dark the tail lights turn brake-bright instead
var blinker_meshes: Array[MeshInstance3D] = []  # [left, right] amber blinkers
var braking := false
var signal_side := 0  # -1 left, 1 right, 0 none: the blinker that is on
var honks := 0  # how many times this car has honked
var _brake_hold := 0.0
var _blink_t := 0.0
var _signal_off := 0.0  # seconds the blinker stays on after the turn
var _plan := {}  # the street to take at the coming corner: {"opt": [...] or [], "side": int}
var _horn_state := {}
var _horn: AudioStreamPlayer3D
var model_holder: Node3D  # the fitted car model, copied for a carjacked car
var open_check := Callable()  # (Vector2) -> bool, placement.gd's is_open: for a carjacked driver's walk
var _lane_shift := 0.0  # metres moved over towards the middle of the street, passing a standing car
var _swerve := 0.0  # where _lane_shift is heading
var _held_by_car := 0.0  # seconds held up by a standing car
var _swerve_left := 0.0  # metres still to drive moved over
var _aside := 0.0  # the _lane_shift that lets the nearest car coming the other way past
var _meet_at := INF  # how near that car is
var _tight := false  # and there isn't room to pass them yet
var _stood := 0.0  # seconds it has stood for other traffic, or the player's car
var _past := {}  # the cars standing at a corner that it is creeping past
var _recycle_t := 0.0
var _stranded := false  # at the end of a one-way street that leaves the map: it needs a new spot
var _rng := RandomNumberGenerator.new()  # its own, so moving a car changes nothing the run's seed places
static var _tried_frame := -1  # the physics frame a car last looked for a spot in: one a frame

func _ready() -> void:
	add_to_group("traffic")
	sync_to_physics = false
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 1.4, LENGTH)
	col.shape = box
	col.position.y = 0.7
	add_child(col)
	var model := Art.car_model()
	var body := AABB(Vector3(-0.95, 0.0, -LENGTH * 0.5), box.size)
	if model:
		var holder := Node3D.new()
		holder.add_child(model)
		Art.fit(holder, LENGTH)
		add_child(holder)
		model_holder = holder
		var fitted := Art._aabb(holder, Transform3D.IDENTITY)  # in car space
		if fitted.size != Vector3.ZERO:
			body = fitted
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = box.size
		mi.mesh = bm
		mi.position.y = 0.7
		add_child(mi)
	light_mesh = MeshInstance3D.new()
	light_mesh.mesh = car_lights(body)
	light_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light_mesh.visible = lit > 0.01
	add_child(light_mesh)
	# Brake lights and blinkers: small meshes over the lamps with shared materials,
	# hidden until needed, so a car that isn't braking or turning draws nothing extra.
	var signals := signal_meshes(body)
	for k in signals.size():
		var mi := MeshInstance3D.new()
		mi.mesh = signals[k]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		add_child(mi)
		if k == 0:
			brake_mesh = mi
		else:
			blinker_meshes.append(mi)
	var s: AudioStream = Art.res(Art.SFX + "engine.ogg")
	if s:
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		_engine = AudioStreamPlayer3D.new()
		_engine.stream = s
		_engine.unit_size = 5.0
		_engine.max_distance = 45.0
		_engine.volume_db = -12.0
		add_child(_engine)
		_engine.play(randf() * 6.0)
	_speed = CRUISE

## One mesh for a car's lights, fitted to its body (car space, +Z forward): two
## headlights on the front, two tail lights on the back, and the beam on the road.
static func car_lights(body: AABB) -> ArrayMesh:
	var mats := light_materials()
	var y := body.position.y + body.size.y * 0.3
	var x := body.size.x * 0.32
	var cx := body.position.x + body.size.x * 0.5
	var front := body.end.z + 0.01
	var back := body.position.z - 0.01
	var mesh := ArrayMesh.new()
	var lamp := BoxMesh.new()
	lamp.size = Vector3(0.38, 0.18, 0.04)
	for k in 2:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for sx in [-1.0, 1.0]:
			st.append_from(lamp, 0, Transform3D(Basis(), Vector3(cx + sx * x, y, front if k == 0 else back)))
		st.commit(mesh)
		mesh.surface_set_material(k, mats[k])
	# The beam: a quad on the road ahead, brightest at the bumper. The car sits at
	# y 0.08 on the street, so 0.04 up puts the beam just above the asphalt.
	var hw := body.size.x * 0.75
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners := [Vector3(cx - hw, 0.04, front), Vector3(cx + hw, 0.04, front),
		Vector3(cx + hw * 1.6, 0.04, front + BEAM), Vector3(cx - hw * 1.6, 0.04, front + BEAM)]
	var uvs := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
	for i in [0, 1, 2, 0, 2, 3]:
		st.set_normal(Vector3.UP)
		st.set_uv(uvs[i])
		st.add_vertex(corners[i])
	st.commit(mesh)
	mesh.surface_set_material(2, mats[2])
	return mesh

## [brake lights, left blinker, right blinker] for a car body (car space, +Z forward,
## so the driver's right is -X). The brake lights sit just behind the tail lights and
## cover them; each blinker is a front and a rear lamp at that corner.
static func signal_meshes(body: AABB) -> Array:
	var mats := light_materials()
	var y := body.position.y + body.size.y * 0.3
	var cx := body.position.x + body.size.x * 0.5
	var front := body.end.z + 0.02
	var back := body.position.z - 0.02
	var brake := BoxMesh.new()
	brake.size = Vector3(0.4, 0.2, 0.04)
	var amber := BoxMesh.new()
	amber.size = Vector3(0.22, 0.15, 0.04)
	var out := []
	var parts := [
		[brake, [Vector3(cx - body.size.x * 0.32, y, back), Vector3(cx + body.size.x * 0.32, y, back)], mats[3]],
	]
	for side in [-1.0, 1.0]:  # left (+X), then right (-X)
		var sx: float = cx - side * body.size.x * 0.44
		parts.append([amber, [Vector3(sx, y + 0.02, front), Vector3(sx, y + 0.17, back)], mats[4]])
	for p in parts:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for at in p[1]:
			st.append_from(p[0], 0, Transform3D(Basis(), at))
		var mesh := st.commit()
		mesh.surface_set_material(0, p[2])
		out.append(mesh)
	return out

func start(p: PackedVector2Array, hw: float, seg: int, dir: int) -> void:
	path = p
	half_width = hw
	street = _street_with(p)
	_seg = seg
	_dir = dir if allows(street, dir) else 1
	_t = 0.0
	_plan = {}
	_stranded = false
	_past.clear()
	_set_signal(0)
	_apply()

func _street_with(pts: PackedVector2Array) -> Dictionary:
	for st in network:
		if st.pts == pts:
			return st
	return {}

## The speed the car keeps to on a street of the network when nothing is in its way.
func speed_on(st: Dictionary) -> float:
	return st.get("speed", maxf(cruise, FAST) if st.get("fast", false) else cruise)

## How fast the car is going, m/s.
func current_speed() -> float:
	return _speed

## A copy of the car's fitted model, for the drivable car that replaces it when carjacked.
func model_copy() -> Node3D:
	return model_holder.duplicate() as Node3D if model_holder else null

## Carjacked: the car (now the player's drivable copy) is gone from here, so this one
## starts again on a street RESPAWN_AWAY to RESPAWN_REACH from `from`: out of sight, but
## not at the far end of the map, where nobody would meet it.
func respawn_away(from: Vector2) -> void:
	var opts := []
	var far := []
	for st in network:
		var pts: PackedVector2Array = st.pts
		for i in pts.size() - 1:
			for dir in [1, -1] if allows(st, -1) else [1]:
				var at: Vector2 = pts[i] if dir == 1 else pts[i + 1]  # where start() puts the car
				var d := at.distance_to(from)
				if d >= RESPAWN_AWAY and Outline.within(bounds, at):
					(opts if d <= RESPAWN_REACH else far).append([st, i, dir])
	if opts.is_empty():
		opts = far
	if opts.is_empty():
		return
	var o: Array = opts[randi() % opts.size()]
	_speed = 0.0
	_lane_shift = 0.0
	_swerve = 0.0
	start(o[0].pts, o[0].w * 0.5, o[1], o[2])

## How far right of the middle a car drives on a street this wide. Parked cars sit 1.6 m in
## from the curb; it keeps clear of them.
static func lane_of(half_w: float) -> float:
	return clampf(half_w - 3.6, 1.3, 3.5)

## Goes on from a street near the player if it is too far from them to matter, or has nowhere
## left to drive. With no good spot it stays as it is and tries again later.
func _come_back() -> void:
	if player == null or not is_instance_valid(player):
		return
	var pp := Vector2(player.global_position.x, player.global_position.z)
	var police := is_in_group("patrol")  # the cop director moves those, unless they are stranded
	if not _stranded and (police or Vector2(global_position.x, global_position.z).distance_to(pp) <= RECYCLE_DIST):
		return
	var here := Vector2(global_position.x, global_position.z)
	if _in_view(here, Vector2(global_basis.z.x, global_basis.z.z)) if police else not can_recycle():
		return
	_tried_frame = Engine.get_physics_frames()
	var spot := recycle_spot(pp, _player_heading(), _rng)
	if spot.is_empty():
		return
	_swerve = 0.0
	_lane_shift = 0.0
	_held_by_car = 0.0
	start(spot.street.pts, spot.street.w * 0.5, spot.seg, spot.dir)
	_t = spot.along
	_speed = speed_on(street)
	rotation.y = atan2(spot.way.x, spot.way.y)
	_apply()

## Whether the car may be taken off its street and put on another: nobody is after it, no job
## needs it, and the player doesn't see it go. (A carjacked car is never asked: the player drives
## a drivable_car.gd from then on, and this one has left at once by respawn_away.)
func can_recycle() -> bool:
	if is_in_group("patrol") or has_meta("job_tag") or is_in_group("job_spawn"):
		return false
	for cop in get_tree().get_nodes_in_group("patrol"):
		if cop.chase_target == self:
			return false
	if player == null or not is_instance_valid(player):
		return true
	if global_position.distance_to(player.global_position) > RECYCLE_DIST:
		return true
	return not _in_view(Vector2(global_position.x, global_position.z), Vector2(global_basis.z.x, global_basis.z.z))

## A place for the car to go on from, RECYCLE_NEAR to RECYCLE_FAR metres from `from` and out of
## the player's sight, ahead of them if they are going somewhere (`heading`, or ZERO): {street,
## seg, dir, along (metres along that segment), way (unit vector), at}. {} if a few tries find none.
func recycle_spot(from: Vector2, heading: Vector2, rng: RandomNumberGenerator) -> Dictionary:
	var spots := _net.spots(from, RECYCLE_NEAR, RECYCLE_FAR)
	var ahead := spots.filter(func(s): return (s[3] - from).normalized().dot(heading) > 0.5) if heading != Vector2.ZERO else []
	for i in RECYCLE_TRIES:
		var some: Array = ahead if i < RECYCLE_AHEAD and not ahead.is_empty() else spots
		if some.is_empty():
			break
		# The nearest of three: at the far limit it would soon have driven out of reach again.
		var s: Array = some[rng.randi() % some.size()]
		for more in 2:
			var other: Array = some[rng.randi() % some.size()]
			if other[3].distance_squared_to(from) < s[3].distance_squared_to(from):
				s = other
		var st: Dictionary = s[0]
		var a: Vector2 = st.pts[s[1]]
		var b: Vector2 = st.pts[s[1] + 1]
		# Towards the player, where the street goes both ways: they meet it sooner.
		var dir := 1 if not allows(st, -1) or (b - a).dot(from - s[3]) >= 0.0 else -1
		var way := (b - a).normalized() * dir
		var at: Vector2 = s[3] + Vector2(-way.y, way.x) * lane_of(st.w * 0.5)
		var d := at.distance_to(from)
		if d < RECYCLE_NEAR or d > RECYCLE_FAR or not Outline.within(bounds, at):
			continue
		if places != null and not places.is_open(at, true):
			continue
		# Layers: the world and traffic, people, parked cars, the FDR's middle wall.
		if not Placement.room_for_car(get_world_3d(), at, way, Vector3(2.3, 1.2, LENGTH + RECYCLE_ROOM * 2.0), 1 | 2 | 4 | 16, [get_rid()]):
			continue
		if _in_view(at, way):
			continue
		return {"street": st, "seg": s[1], "dir": dir, "along": s[2] if dir == 1 else a.distance_to(b) - s[2], "way": way, "at": at}
	return {}

## Which way the player is going, on foot or in a car; ZERO if they are hardly moving.
func _player_heading() -> Vector2:
	var who = player.get("vehicle")
	var v = (who if who != null and is_instance_valid(who) else player).get("velocity")
	if v == null or Vector2(v.x, v.z).length() < MOVING:
		return Vector2.ZERO
	return Vector2(v.x, v.z).normalized()

## Whether the player sees a car that stands at `at`, pointing along `way`: some of it is in the
## picture, or nearly, with no building before it. Other cars don't hide it, as they drive off.
## Without a camera (a test) anything in the player's line of sight counts.
func _in_view(at: Vector2, way: Vector2) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null and player == null:
		return false
	var from := cam.global_position if cam else player.global_position + Vector3(0, 1.6, 0)
	var facing := -cam.global_basis.z if cam else Vector3.FORWARD
	var fov := 360.0
	if cam:
		var size := get_viewport().get_visible_rect().size
		fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(cam.fov * 0.5)) * size.x / maxf(size.y, 1.0))) + 2.0 * VIEW_SLACK
	var through: Array[RID] = []
	for group in ["traffic", "drivable", "player"]:
		for c in get_tree().get_nodes_in_group(group):
			if c is CollisionObject3D:
				through.append(c.get_rid())
	for part in [0.0, LENGTH * 0.5, -LENGTH * 0.5]:
		var p: Vector2 = at + way * part
		if Perception.sees(from, facing, Vector3(p.x, 1.4, p.y), fov, INF, get_world_3d().direct_space_state, through):
			return true
	return false

func distance_along() -> float:
	# Metres travelled along the current segment.
	return _t

func seg_ends() -> Array:
	# [start, end] of the current segment, in driving order.
	var a := path[_seg]
	var b := path[_seg + 1]
	return [a, b] if _dir == 1 else [b, a]

func _apply() -> void:
	var e := seg_ends()
	var a: Vector2 = e[0]
	var b: Vector2 = e[1]
	var fwd := (b - a).normalized()
	var right := Vector2(-fwd.y, fwd.x)
	var lane := lane_of(half_width) - _lane_shift
	var p := a + fwd * _t + right * lane
	global_position = Vector3(p.x, 0.08, p.y)
	var want := atan2(fwd.x, fwd.y)
	rotation.y = lerp_angle(rotation.y, want, 0.25)

func _blocked() -> bool:
	return _blocker() != BLOCK_NONE

## What holds the car up: BLOCK_PLAYER, BLOCK_TRAFFIC (a car or a cop ahead), BLOCK_PARKED
## (a car the player left standing in the lane) or BLOCK_NONE. Notes on the way what cars
## coming the other way need of it (_aside, _tight).
func _blocker() -> int:
	var e := seg_ends()
	var d2: Vector2 = (e[1] - e[0]).normalized()
	var fwd := Vector3(d2.x, 0, d2.y)
	var here := global_position
	var reach := look_ahead(_speed)
	_aside = 0.0
	_meet_at = INF
	_tight = false
	var check := func(other: Vector3) -> bool:
		var to := other - here
		if to.y > OVER:
			return false
		to.y = 0
		var ahead := to.dot(fwd)
		var side := (to - fwd * ahead).length()
		return ahead > 0.5 and ahead < reach and side < 2.2
	var held := false
	for c in get_tree().get_nodes_in_group("traffic"):
		if c == self:
			continue
		if _meets(c, fwd):
			held = (_meeting(c, fwd, reach) and not _gets_past(c, fwd)) or held
		elif check.call(c.global_position):
			held = not _gets_past(c, fwd) or held
		else:
			_past.erase(c)
	var theirs = player.get("vehicle") if player else null
	if theirs != null and is_instance_valid(theirs) and _meets(theirs, fwd):
		if _meeting(theirs, fwd, reach) and not _gets_past_theirs(theirs, fwd):
			return BLOCK_PLAYER
	elif player and theirs != null and is_instance_valid(theirs) and check.call(player.global_position) and _gets_past_theirs(theirs, fwd):
		pass
	elif player and check.call(player.global_position):
		# Only a player out on the road holds the car up; the sidewalk is theirs.
		var streets := network if not network.is_empty() else [{"pts": path, "w": half_width * 2.0}]
		if on_roadway(Vector2(player.global_position.x, player.global_position.z), streets):
			return BLOCK_PLAYER
	for c in get_tree().get_nodes_in_group("drivable"):
		if c.occupant == null and check.call(c.global_position):
			return BLOCK_PARKED
	if held:
		return BLOCK_TRAFFIC
	for c in get_tree().get_nodes_in_group("cops"):
		if check.call(c.global_position):
			return BLOCK_TRAFFIC
	return BLOCK_NONE

## Whether another car faces this one, so that the two have to pass each other.
func _meets(c: Node3D, fwd: Vector3) -> bool:
	return c.global_basis.z.dot(fwd) < -0.7

## Cars that come to a corner from different sides can each end up waiting for another. One that
## has stood for a while, for a car that stands too, creeps on if there is really room for it;
## and of two that are already touching, each in the other's way, the older goes.
func _gets_past(c: Node3D, fwd: Vector3) -> bool:
	if not _past.has(c) and (_stood < CROSS_WAIT or c._stood < CROSS_WAIT):
		return false
	var facing := c.global_basis.z.dot(fwd)
	var older: bool = get_instance_id() < c.get_instance_id() and absf(facing) < 0.7 and (_past.has(c) or c._waits_for(self))
	if facing > 0.7 or not (older or _clear_of(c, fwd)):
		_past.erase(c)
		return false
	_past[c] = true
	_tight = true
	return true

## The same with the player's car, when they have stood in the way with it for longer.
func _gets_past_theirs(car: Node3D, fwd: Vector3) -> bool:
	if not _past.has(car) and _stood < PLAYER_WAIT:
		return false
	if car.global_basis.z.dot(fwd) > 0.7 or not _clear_of(car, fwd):
		_past.erase(car)
		return false
	_past[car] = true
	_tight = true
	return true

## Whether the car can go a little further without touching another.
func _clear_of(c: Node3D, fwd: Vector3) -> bool:
	var on := Transform3D(Basis(Vector3.UP, atan2(fwd.x, fwd.z)), global_position + fwd * CREEP)
	return Pursuit.footprint_gap(c.global_transform, on) > 0.3

func _waits_for(c: Node3D) -> bool:
	var e := seg_ends()
	var fwd: Vector2 = (e[1] - e[0]).normalized()
	var to := Vector2(c.global_position.x - global_position.x, c.global_position.z - global_position.z)
	return to.dot(fwd) > 0.5 and to.dot(fwd) < look_ahead(_speed) and absf(to.cross(fwd)) < 2.2

## A car coming the other way: notes how far over it takes to pass it, and returns whether it
## is too near to go on before there is room. They pass on the side they are on already, which
## both work out from the same two headings, so they never both go for the same one.
func _meeting(c: Node3D, fwd: Vector3, reach: float) -> bool:
	var to := c.global_position - global_position
	var ahead := to.dot(fwd)
	var side := to.dot(Vector3(-fwd.z, 0.0, fwd.x))  # to the right
	if absf(to.y) > OVER or ahead < -LENGTH or ahead > maxf(MEET_REACH, reach * 1.5) or absf(side) > MEET + 1.0:
		return false
	if absf(ahead) < _meet_at:
		_meet_at = absf(ahead)
		var between := global_basis.z - c.global_basis.z
		var left := to.dot(Vector3(-between.z, 0.0, between.x)) > 0.0
		_aside = maxf(_lane_shift + MEET - side, 0.0) if left else minf(_lane_shift - MEET - side, 0.0)
	if ahead < 0.5 or absf(side) > 2.2:
		return false
	_tight = true
	return ahead < MEET_STOP

## Whether the car can go a little further over (`way` 1 to the right, -1 to the left): no wall,
## parked car or person there.
func _room_aside(way: float) -> bool:
	var e := seg_ends()
	var fwd: Vector2 = (e[1] - e[0]).normalized()
	var p := Vector2(global_position.x, global_position.z) + Vector2(-fwd.y, fwd.x) * 0.3 * way
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 1.0, LENGTH)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(Basis(Vector3.UP, atan2(fwd.x, fwd.y)), Vector3(p.x, 0.8, p.y))
	q.collision_mask = 1 | 2 | 4 | 16  # the world and traffic, people, parked cars, the FDR's middle wall
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

## Picks the street to take at the end of this OSM way: {"opt": [street, dir, seg] or
## [] for a U-turn, "side": the blinker for it}. Picked ahead of the corner, so the
## blinker can show where the car is going.
func _pick_next() -> Dictionary:
	# Carry on along another street that starts here, preferring not to double back.
	# U-turn only at a real dead end.
	var end_p: Vector2 = path[path.size() - 1] if _dir == 1 else path[0]
	var heading: Vector2 = (path[path.size() - 1] - path[path.size() - 2]) if _dir == 1 else (path[0] - path[1])
	heading = heading.normalized()
	var opts := _corner_options(end_p, heading)
	if opts.is_empty():
		return {"opt": [], "side": -1}  # a U-turn swings out to the left
	var o: Array = opts[randi() % opts.size()]
	return {"opt": o, "side": turn_side(heading, o[3])}

## The streets the car can take at the end of this OSM way: [street, dir, seg, out].
func _corner_options(end_p: Vector2, heading: Vector2) -> Array:
	return _net.at(end_p).filter(func(o): return o[0].pts != path and o[3].dot(heading) > -0.5)

func _next_street() -> void:
	# At the end of this OSM way: take the street picked on the way to the corner.
	var plan := _plan if not _plan.is_empty() else _pick_next()
	_plan = {}
	if signal_side != 0:
		_signal_off = 0.6  # the blinker goes off just after the turn
	var o: Array = plan.opt
	if o.is_empty():
		_turn_back()
		return
	street = o[0]
	path = o[0].pts
	half_width = o[0].w * 0.5
	_dir = o[1]
	_seg = o[2]

## Round and back the way it came; on a one-way street, which has nowhere to do that, off
## to another street near the player, as soon as they aren't looking. (The network's one-way
## streets all lead on, so that is only for the edge of the map.)
func _turn_back() -> void:
	if allows(street, -_dir):
		_dir = -_dir
	elif player == null:
		respawn_away(Vector2(global_position.x, global_position.z))
	else:
		_stranded = true
		_recycle_t = RECYCLE_CHECK

## Metres left to the end of this OSM way, or `cap` if it is further than that.
func _to_corner(cap: float) -> float:
	var left := -_t
	var s := _seg
	while s >= 0 and s < path.size() - 1:
		left += path[s].distance_to(path[s + 1])
		if left >= cap:
			return cap
		s += _dir
	return maxf(left, 0.0)

func _set_signal(side: int) -> void:
	if side != signal_side:
		signal_side = side
		_blink_t = 0.0
	for k in blinker_meshes.size():
		var on := signal_side == (-1 if k == 0 else 1) and blink_on(_blink_t)
		if blinker_meshes[k].visible != on:
			blinker_meshes[k].visible = on

## Brake lights on or off. After dark the tail lights already draw, so braking swaps
## their surface to the shared brake material (no extra draw call); by day a small
## brake mesh shows instead.
func _show_brakes() -> void:
	var night := light_mesh != null and light_mesh.visible
	if brake_mesh:
		brake_mesh.visible = braking and not night
	if light_mesh:
		light_mesh.set_surface_override_material(1, light_materials()[3] if braking and night else null)

func _honk(kind: int) -> void:
	honks += 1
	# Headless runs (tests, the autotest) have nothing to hear, and a playing stream
	# would linger at exit; the count still goes up.
	if DisplayServer.get_name() == "headless":
		return
	if _horn == null:
		_horn = AudioStreamPlayer3D.new()
		_horn.unit_size = 7.0
		_horn.max_distance = 70.0
		_horn.volume_db = -9.0
		_horn.pitch_scale = randf_range(0.88, 1.15)  # every car its own horn
		_horn.position = Vector3(0, 0.8, LENGTH * 0.4)
		add_child(_horn)
	_horn.stream = horn_stream(kind)
	_horn.play()

## True if driving along segment e (from seg_ends()) takes the car further from the city.
func _heading_out(e: Array, here: Vector2) -> bool:
	return (e[1] - e[0]).dot(Outline.nearest_within(bounds, here) - here) < 0.0

func _physics_process(delta: float) -> void:
	if path.size() < 2:
		return
	_recycle_t += delta
	if _recycle_t >= RECYCLE_CHECK and _tried_frame != Engine.get_physics_frames():
		_recycle_t = 0.0
		_come_back()
	if _stranded:
		_speed = 0.0
		return
	var blocker := _blocker()
	var in_car: bool = blocker == BLOCK_PLAYER and player.get("vehicle") != null
	_stood = _stood + delta if (blocker == BLOCK_TRAFFIC or in_car) and _speed < 0.1 else 0.0
	# A car left in the lane: wait a moment, then move over and pass it.
	# It stays over for SWERVE_PAST metres, past the car, then moves back into its lane.
	_held_by_car = _held_by_car + delta if blocker == BLOCK_PARKED else 0.0
	if _held_by_car >= SWERVE_WAIT and _swerve == 0.0:
		_swerve = SWERVE
		_swerve_left = SWERVE_PAST
	if _swerve > 0.0:
		if blocker == BLOCK_PARKED:
			blocker = BLOCK_NONE
		if _lane_shift >= SWERVE - 0.01:
			_swerve_left -= _speed * delta
			if _swerve_left <= 0.0:
				_swerve = 0.0
	var shift_to := _swerve if _swerve > 0.0 else clampf(_aside, -MEET_ASIDE, MEET_ASIDE)
	if _swerve == 0.0 and absf(shift_to) > absf(_lane_shift) and not _room_aside(-signf(shift_to)):
		shift_to = _lane_shift
	_lane_shift = move_toward(_lane_shift, shift_to, SWERVE_RATE * delta)
	var target := 0.0 if blocker != BLOCK_NONE else speed_on(street)
	if _tight:
		target = minf(target, MEET_CRAWL)
	# Pick the street at the coming corner early, blink towards it, slow for the turn.
	var corner := _to_corner(SIGNAL_LEAD)
	if corner < SIGNAL_LEAD and _plan.is_empty() and network.size() > 0:
		_plan = _pick_next()
	if not _plan.is_empty():
		_signal_off = 0.0
		if _plan.side != 0 and corner < SLOW_LEAD:
			target = minf(target, TURN_SPEED)
		if not _plan.opt.is_empty():
			# Down in time to what the next street is driven at.
			var next_speed := speed_on(_plan.opt[0])
			target = minf(target, sqrt(next_speed * next_speed + 20.0 * corner))
	elif _signal_off > 0.0:
		_signal_off -= delta
	_blink_t += delta
	_set_signal(_plan.side if not _plan.is_empty() else (signal_side if _signal_off > 0.0 else 0))
	_brake_hold = BRAKE_HOLD if brake_lit(target, _speed) else maxf(0.0, _brake_hold - delta)
	var brake_now := _brake_hold > 0.0
	if brake_now != braking:
		braking = brake_now
		_show_brakes()
	var honk := horn_step(_horn_state, blocker, _speed, delta, randf())
	if honk != HONK_NONE:
		_honk(honk)
	_speed = move_toward(_speed, target, (14.0 if target < _speed else accel) * delta)
	_t += _speed * delta
	var e := seg_ends()
	var seg_len: float = e[0].distance_to(e[1])
	while _t > seg_len:
		_t -= seg_len
		var next := _seg + _dir
		if next < 0 or next >= path.size() - 1:
			_next_street()
			if _stranded:
				_t = seg_len
				break
		else:
			_seg = next
		e = seg_ends()
		seg_len = e[0].distance_to(e[1])
	var here := Vector2(global_position.x, global_position.z)
	if not Outline.within(bounds, here) and _t > 1.0 and _heading_out(e, here):
		# Past the edge of the city: U-turn in place, back the way we came. Once turned,
		# the car heads back in, so this doesn't fire again while it is still outside.
		if allows(street, -_dir):
			_t = maxf(seg_len - _t, 0.0)
		_turn_back()
		_plan = {}  # the corner it was heading for is behind it now
	_apply()
	if _engine:
		_engine.pitch_scale = 0.7 + 0.5 * clampf(_speed / CRUISE, 0.0, 2.0)
