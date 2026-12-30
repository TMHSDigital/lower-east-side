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

const Ground := preload("res://scripts/world/ground.gd")
const StreetLights := preload("res://scripts/street_lights.gd")
const Outline := preload("res://scripts/world/outline.gd")
const Cars := preload("res://scripts/cars.gd")
const TrafficNet := preload("res://scripts/traffic_net.gd")
const Placement := preload("res://scripts/placement.gd")
const Perception := preload("res://scripts/npc/perception.gd")
const Pursuit := preload("res://scripts/vehicles/pursuit.gd")
const Spray := preload("res://scripts/world/spray.gd")
const CarBody := preload("res://scripts/vehicles/car_body.gd")
const Tires := preload("res://scripts/vehicles/tires.gd")
const LENGTH := 4.8
const SINK := 0.08 + Ground.CURB  # it rides at y 0.08, and is drawn on the roadway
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
const PASS_GAP := 0.25  # meters the car leaves between itself and one left standing that it moves over for
const PASS_LEAST := 0.05  # and with this much it needn't move over at all
const PASS_FAR := 14.0  # meters of its way that have to be clear where it moves over to
const PASS_STEP := 0.2  # meters between two places tried
const PASS_LEFT := 1.5  # meters it goes further over to the left rather than to the right, unless that is hardly at all
const PASS_RETRY := 20  # physics steps before it looks for a way past again when there is none
const CURB := 1.0  # meters the middle of the car keeps from the curb
const TURN := 0.7  # cos of the angle from which a corner is a turn, which it comes out of in its lane
const TURN_EARLY := 2.5  # meters before the corner it may turn already, with a car left on the corner
const SWERVE_WAIT := 1.0  # seconds held up by a standing car before it swerves
const ONCOMING := 35.0  # meters ahead it looks for cars coming the other way before that
const ONCOMING_WAIT := 10.0  # seconds it lets them go first at most
const SWERVE_RATE := 1.5  # metres a second sideways while swerving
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
# Cars that all stand in each other's way: one of them backs up, and lets the others go first.
const BACK_WAIT := 2.0  # seconds it stands like that first, up to twice as many
const BACK_SOON := 9.0  # seconds after which it no longer leaves that to another car close by
const BACK_UP := 5.0  # metres
const BACK_FAR := 10.0  # at most, while it is still across the way of one that waits for it
const BACK_MIN := 2.5  # metres it has to have for that; with less, the one behind it has to
const BACK_OVER := 4.0  # how far past the start of its stretch: some at a corner are a metre or two long
const BACK_SPEED := 1.5  # m/s
const BACK_REST := 4.0  # seconds it then stays there
const BACK_LONG := 10.0  # and as many more at most while one ahead of it still stands in the knot
const TURN_ELSE := 1.0  # seconds a car waits for room round the corner before it takes another street
const GIVE_UP := 15.0  # seconds held up after which it goes on from another street, if out of sight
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
	return maxf(LOOKAHEAD, LENGTH + 1.6 + speed * speed / 28.0)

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
	Cars.signal_power(lit)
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
var chassis: Node3D  # vehicles/car_body.gd: the model on its springs, and the lamps with it
var open_check := Callable()  # (Vector2) -> bool, placement.gd's is_open: for a carjacked driver's walk
var _lane_shift := 0.0  # metres moved over towards the middle of the street, passing a standing car
var _passing: Node3D = null  # the car left in its lane, just ahead or beside it, that it has to pass
var _swerve := 0.0  # the _lane_shift that takes
var _look_in := 0  # physics steps until it may look for one again, having found none
var _turn_at := INF  # where on this stretch it turns off, if that is before the end
var _next_shift := 0.0  # the _lane_shift it comes out of the coming corner with
var _held_by_car := 0.0  # seconds held up by a standing car
var _aside := 0.0  # the _lane_shift that lets the nearest car coming the other way past
var _meet_at := INF  # how near that car is
var _tight := false  # and there isn't room to pass them yet
var _stood := 0.0  # seconds it has stood for other traffic, or the player's car
var _past := {}  # the cars standing at a corner that it is creeping past
var _knot := false  # what holds it up stands too, and isn't just the car ahead in a queue
var _hemmed := false  # it can't get past a car left in its lane for another in traffic beside it
var _asks := false  # it would back up, but for the car behind it: that one should
var _at_corner := false  # held up at the end of its street, by a car where it comes out
var _patience := BACK_WAIT
var _back := 0.0  # metres still to back up
var _backed := 0.0  # metres it has backed up this time
var _rest_more := 0.0  # what is left of BACK_LONG
var _rest := 0.0  # seconds it still leaves the others to go
var _held_t := 0.0  # seconds since it last drove on properly, held up
var _recycle_t := 0.0
var flat_t := -1.0  # seconds since a tire went flat, below 0 without a flat
var _stands := false  # it has pulled over with it
var _stranded := false  # at the end of a one-way street that leaves the map: it needs a new spot
var _rng := RandomNumberGenerator.new()  # its own, so moving a car changes nothing the run's seed places
static var _places := {}  # half a street's width -> _shifts()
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
	chassis = CarBody.new()
	chassis.position.y = -SINK
	add_child(chassis)
	var holder := _new_model()
	var body := AABB(Vector3(-0.95, 0.0, -LENGTH * 0.5), box.size)
	if holder:
		model_holder = holder
		var fitted := Art._aabb(holder, Transform3D.IDENTITY)  # in car space
		chassis.setup(holder, self)
		if fitted.size != Vector3.ZERO:
			body = fitted
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = box.size
		mi.mesh = bm
		mi.position.y = 0.7
		chassis.sprung.add_child(mi)
	light_mesh = MeshInstance3D.new()
	light_mesh.mesh = car_lights(body, Cars.about(holder))
	light_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light_mesh.visible = lit > 0.01
	chassis.sprung.add_child(light_mesh)
	# Brake lights and blinkers: the glass of the car's own lamps (cars.gd), lit, with shared
	# materials; boxes over them for a car without a model. Hidden until needed, so a car that isn't braking or turning draws nothing extra.
	var signals := signal_meshes(body, Cars.about(holder))
	for k in signals.size():
		var mi := MeshInstance3D.new()
		mi.mesh = signals[k]
		var own := Cars.tail_lamps(holder) if k == 0 else Cars.signal_lamps(holder, 1 if k == 1 else -1)
		if own:
			mi.mesh = own
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		chassis.sprung.add_child(mi)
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

func signals_of() -> Array:
	return [brake_mesh] + blinker_meshes

## What it looks like; a patrol car has its own.
func _new_model() -> Node3D:
	return Cars.pick(Cars.TRAFFIC)

## One mesh for a car's lights, fitted to its body (car space, +Z forward): two
## headlights on the front, two tail lights on the back (where `about`, from cars.gd, says its
## lamps are), and the beam on the road.
static func car_lights(body: AABB, about: Dictionary) -> ArrayMesh:
	var mats := light_materials()
	var cx := body.position.x + body.size.x * 0.5
	var front := body.end.z + 0.01
	var mesh := ArrayMesh.new()
	for k in 2:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var at: Array = about["head" if k == 0 else "tail"]
		var lamp := BoxMesh.new()
		lamp.size = Vector3(at[3], at[4], 0.04)
		for sx in [-1.0, 1.0]:
			st.append_from(lamp, 0, Transform3D(Basis(), Vector3(cx + sx * at[0], at[1], at[2])))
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

## [brake lights, left blinker, right blinker] as plain boxes, for a car whose own lamps can't be
## lit (cars.gd, tail_lamps() and signal_lamps()), for a car body (car space, +Z forward,
## so the driver's right is -X). The brake lights sit just behind the tail lights and
## cover them; each blinker is a front and a rear lamp at that corner.
static func signal_meshes(body: AABB, about: Dictionary) -> Array:
	var mats := light_materials()
	var cx := body.position.x + body.size.x * 0.5
	var head: Array = about.head
	var tail: Array = about.tail
	var brake := BoxMesh.new()
	brake.size = Vector3(tail[3] + 0.02, tail[4] + 0.02, 0.05)
	var amber := BoxMesh.new()
	amber.size = Vector3(0.12, 0.12, 0.05)
	var out := []
	var parts := [
		[brake, [Vector3(cx - tail[0], tail[1], tail[2]), Vector3(cx + tail[0], tail[1], tail[2])], mats[3]],
	]
	for side in [-1.0, 1.0]:  # left (+X), then right (-X)
		parts.append([amber, [Vector3(cx - side * (head[0] + head[3] * 0.5 + 0.05), head[1], head[2] - 0.03),
			Vector3(cx - side * (tail[0] + tail[3] * 0.5 - 0.06), tail[1], tail[2] - 0.02)], mats[4]])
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
	_reset_moves()
	_set_signal(0)
	_apply()
	_there_at_once()

## The physics only brings a body like this to its new place with its next step, as if it drove there.
## Put on another street, it would stand in its old place until then, solid and at tens of thousands
## of m/s, and throw whatever touches it: a car just taken from traffic is right inside it (#141).
## A body that has just become kinematic is put there at once, and at rest.
func _there_at_once() -> void:
	PhysicsServer3D.body_set_mode(get_rid(), PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_mode(get_rid(), PhysicsServer3D.BODY_MODE_KINEMATIC)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, global_transform)

## Drops whatever the car was in the middle of among the others: passing one, making room,
## backing up, waiting. For one that is put somewhere else, or leaves its lane.
func _reset_moves() -> void:
	_lane_shift = 0.0
	_passing = null
	_swerve = 0.0
	_look_in = 0
	_turn_at = INF
	_held_by_car = 0.0
	_aside = 0.0
	_meet_at = INF
	_tight = false
	_stood = 0.0
	_past.clear()
	_knot = false
	_hemmed = false
	_asks = false
	_at_corner = false
	_patience = BACK_WAIT
	_back = 0.0
	_backed = 0.0
	_rest = 0.0
	_rest_more = 0.0
	_held_t = 0.0
	_stranded = false
	_stands = false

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
	return chassis.copy_model()

## Somebody drove into it at `hard` m/s, throwing it `way`, and met it `at`: it rocks, and a hard
## knock leaves a dent. It drives on as before.
func struck(way: Vector3, hard: float, at := Vector3.INF) -> void:
	var local := global_basis.inverse() * Vector3(way.x, 0.0, way.z).normalized()
	chassis.knock(local, hard)
	if hard >= CarBody.DENTS_FROM:
		chassis.dent(CarBody.struck_at(local, Vector2(0.95, LENGTH * 0.47), to_local(at) if at != Vector3.INF else at), local, hard)

## A shot let the air out of tire `k`. It rolls on slowly until it finds a place to pull over, and
## stands there with its hazard lights on. False if that one was flat already.
func burst(k: int) -> bool:
	if not chassis.flatten(k):
		return false
	chassis.knock(Vector3(0.4 if k % 2 == 0 else -0.4, 0.0, 0.4), 4.0)
	if flat_t < 0.0:
		flat_t = 0.0
	return true

func wheels_at() -> Array:
	return chassis.wheels_at() if visible else []

## All its tires are good, and it drives on.
func fix_tires() -> void:
	chassis.new_tires()
	flat_t = -1.0
	_stands = false
	_blink_t = 0.0
	for m in blinker_meshes:
		m.visible = false
	signal_side = 0

## One step with a flat. True while it stands: the rest of its step is skipped.
func _with_a_flat(delta: float) -> bool:
	flat_t += delta
	if not _stands:
		var far := flat_t >= Tires.LIMP_FOR and minf(_to_corner(Tires.CORNER + 1.0), _from_corner()) > Tires.CORNER
		if not far and flat_t < Tires.LIMP_FOR + Tires.LIMP_MOST:
			return false
		_stands = true
		_plan = {}
		_blink_t = 0.0
	if _speed > 0.0:
		_speed = move_toward(_speed, 0.0, 6.0 * delta)
		_t = minf(_t + _speed * delta, seg_ends()[0].distance_to(seg_ends()[1]))
		_slide(-Tires.ASIDE, delta)
	_apply()
	braking = _speed > 0.0
	_show_brakes()
	signal_side = 0
	_blink_t += delta
	for m in blinker_meshes:
		m.visible = blink_on(_blink_t)
	if flat_t > Tires.LIMP_MOST + Tires.FIXED:
		fix_tires()
	return true

## It knocked something over (world/knocks.gd), and drives on a little slower.
func met_thing(way: Vector3, lost: float, hard: float, _hurt: float) -> void:
	_speed *= 1.0 - lost
	chassis.knock(global_basis.inverse() * -way, hard)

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
	if model_holder:
		Cars.set_plate(model_holder, Cars.next_plate())  # the number went with the car, and the dents
		chassis.mend()
		fix_tires()
	start(o[0].pts, o[0].w * 0.5, o[1], o[2])

## How far right of the middle a car drives on a street this wide. Parked cars sit 1.6 m in
## from the curb; it keeps clear of them.
static func lane_of(half_w: float) -> float:
	return clampf(half_w - 3.6, 1.3, 3.5)

## Goes on from a street near the player if it is too far from them to matter, has nowhere
## left to drive or gets nowhere in a jam. With no good spot it stays as it is and tries again later.
func _come_back() -> void:
	if player == null or not is_instance_valid(player):
		return
	var pp := Vector2(player.global_position.x, player.global_position.z)
	var police := is_in_group("patrol")  # the cop director moves those, unless they are stranded
	var given_up := _stranded or ((_held_t > GIVE_UP or (_stands and flat_t > Tires.STANDS)) and not police)
	if not given_up and (police or Vector2(global_position.x, global_position.z).distance_to(pp) <= RECYCLE_DIST):
		return
	var here := Vector2(global_position.x, global_position.z)
	if _in_view(here, Vector2(global_basis.z.x, global_basis.z.z)) if police else not can_recycle():
		return
	_tried_frame = Engine.get_physics_frames()
	var spot := recycle_spot(pp, _player_heading(), _rng)
	if spot.is_empty():
		return
	start(spot.street.pts, spot.street.w * 0.5, spot.seg, spot.dir)
	chassis.mend()
	fix_tires()
	_t = spot.along
	_speed = speed_on(street)
	rotation.y = atan2(spot.way.x, spot.way.y)
	_apply()
	_there_at_once()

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
	var check := func(other: Vector3, wide := 2.2) -> bool:
		var to := other - here
		if to.y > OVER:
			return false
		to.y = 0
		var ahead := to.dot(fwd)
		var side := (to - fwd * ahead).length()
		return ahead > 0.5 and ahead < reach and side < wide
	var left := []  # the cars to pass as if they were left standing there
	var held := false
	var far := maxf(24.0, reach * 1.5)  # nothing below looks further
	for c in get_tree().get_nodes_in_group("traffic"):
		if c == self:
			continue
		var there: Vector3 = c.global_position
		if absf(there.x - here.x) > far or absf(there.z - here.z) > far:
			_past.erase(c)
			continue
		var in_way: bool = _meeting(c, fwd, reach) if _meets(c, fwd) else check.call(c.global_position, _reach_across(c, fwd))
		if _passes(c) and not c._stands:
			left.append(c)
		if not in_way:
			_past.erase(c)
			held = held or _lets_through(c, c.global_basis.z * c._speed, fwd)
		elif not _passes(c) and not _gets_past(c, fwd):
			held = true
			_knot = _knot or (c._speed < 0.3 and (c._asks or c.global_basis.z.dot(fwd) < 0.7))
	left.append_array(_left_cars())
	var passes := _has_to_pass(left, reach - LENGTH)
	var theirs = player.get("vehicle") if player else null
	if theirs != null and is_instance_valid(theirs) and _meets(theirs, fwd):
		if _meeting(theirs, fwd, reach) and not _gets_past_theirs(theirs, fwd):
			_knot = absf(theirs.speed) < 0.5
			return BLOCK_PLAYER
	elif player and theirs != null and is_instance_valid(theirs):
		if check.call(theirs.global_position, _reach_across(theirs, fwd)):
			if not _gets_past_theirs(theirs, fwd):
				_knot = absf(theirs.speed) < 0.5 and (theirs.global_basis.z.dot(fwd) < -0.3 or _in_front_of(theirs))
				return BLOCK_PLAYER
		elif _lets_through(theirs, theirs.velocity, fwd):
			return BLOCK_PLAYER
	elif player and check.call(player.global_position):
		# Only a player out on the road holds the car up; the sidewalk is theirs.
		var streets := network if not network.is_empty() else [{"pts": path, "w": half_width * 2.0}]
		if on_roadway(Vector2(player.global_position.x, player.global_position.z), streets):
			return BLOCK_PLAYER
	if passes:
		return BLOCK_PARKED
	if held:
		return BLOCK_TRAFFIC
	for c in get_tree().get_nodes_in_group("cops"):
		if check.call(c.global_position):
			return BLOCK_TRAFFIC
	for n in get_tree().get_nodes_in_group("lying"):
		if check.call(n.global_position) and Ground.height_at(Vector2(n.global_position.x, n.global_position.z)) < 0.0:
			return BLOCK_TRAFFIC
	return BLOCK_NONE

## Whether the car goes round one of the others on the road as if it had been left there: one that
## stands with a flat.
func _passes(c: Node3D) -> bool:
	return c._stands

## The cars that stand where they are: left there by the player, or pulled over with a flat.
func _left_cars() -> Array:
	var out := get_tree().get_nodes_in_group("drivable").filter(func(c): return c.occupant == null)
	out.append_array(get_tree().get_nodes_in_group("traffic").filter(func(c): return c._stands and c != self))
	return out

## Looks along the way the car takes, `far` meters on, for `cars` left standing in it: the one it has
## to pass (_passing), how far over it takes (_swerve), and whether to turn off a little early instead
## (_turn_at). Returns whether one is in the way where the car is now.
func _has_to_pass(cars: Array, far: float) -> bool:
	_turn_at = INF
	_look_in = maxi(_look_in - 1, 0)
	var near := []
	for c: Node3D in cars:
		var to := c.global_position - global_position
		if to.y <= OVER and maxf(absf(to.x), absf(to.z)) < maxf(far, PASS_FAR) + LENGTH + 1.0:
			near.append(c)
	if near.is_empty():
		_swerve = 0.0
		return false
	var on := _way(_lane_shift, far)
	var at := _first_touch(on, near, PASS_LEAST)
	if at < INF and _turns_before(on, at):
		_turn_at = _t + maxf(at - 0.5, 0.0) if on.turn <= _to_corner_of_segment() + 0.01 else INF
	var lane := _way(0.0, PASS_FAR)
	var there := _first_touch(lane, near, PASS_LEAST)
	if there == INF or _turns_before(lane, there):
		_swerve = 0.0
	else:
		_passing = lane.touched
		# Once it is on its way over it stays with that, as long as it is a way through.
		if _swerve == 0.0 or not _gets_through(_swerve, near, PASS_GAP - 0.1, false):
			if _look_in == 0:
				_swerve = _shift_past(near)
				if _swerve == 0.0:
					_look_in = PASS_RETRY
					if _held_by_car > TURN_ELSE:
						_pick_past(near)
	return at < INF and not _turns_before(on, at)

## How far over there is a way past `cars`: the least there is, but rather to the left, as there may
## be parked cars to the right. 0 if there is none.
func _shift_past(cars: Array) -> float:
	for shift in _shifts(half_width):
		if _gets_through(shift, cars, PASS_GAP, true):
			return shift
	return 0.0

## With no way past them, takes another street at the corner, if one is free of them: last of all back
## the way it came.
func _pick_past(cars: Array) -> void:
	if _plan.is_empty():
		return
	var was := _plan
	for i in 5:
		if i == 4 and not allows(street, -_dir):
			break
		_plan = _pick_next() if i < 4 else {"opt": [], "side": -1}
		if _gets_through(0.0, cars, PASS_LEAST, false) or _shift_past(cars) != 0.0:
			return
	_plan = was

## The places across a street this wide that the car may drive in, the one it takes first in front.
static func _shifts(half_w: float) -> Array:
	if not _places.has(half_w):
		var left := lane_of(half_w) + half_w - CURB
		var right := half_w - CURB - lane_of(half_w)
		var out := [left, -right]
		for k in range(1, int(left / PASS_STEP) + 1):
			out.append(k * PASS_STEP)
		for k in range(1, int(right / PASS_STEP) + 1):
			out.append(-k * PASS_STEP)
		var cost := func(shift: float) -> float: return shift if shift > 0.0 else -shift + (0.05 if shift > -0.7 else PASS_LEFT)
		out.sort_custom(func(a, b): return cost.call(a) < cost.call(b))
		_places[half_w] = out
	return _places[half_w]

## The same line down the road, as meters over in the lane of the street it goes straight on into. That
## may be wider, with its lane further to the right. A car that is in its lane stays in it.
static func _carried(shift: float, from_hw: float, to_hw: float) -> float:
	if shift == 0.0 or from_hw == to_hw:
		return shift
	return clampf(shift + lane_of(to_hw) - lane_of(from_hw), -maxf(to_hw - CURB - lane_of(to_hw), 0.0), lane_of(to_hw) + to_hw - CURB)

func _gets_through(shift: float, cars: Array, gap: float, solid: bool) -> bool:
	var way := _way(shift, PASS_FAR)
	var at := _first_touch(way, cars, gap)
	if at < INF and not _turns_before(way, at):
		return false
	if solid:
		for i in range(0, way.poses.size(), 3):
			if way.dist[i] < at and not _fits(way.poses[i]):
				return false
	return true

## Whether the way turns off so soon after `at` meters that the car can turn there already.
static func _turns_before(way: Dictionary, at: float) -> bool:
	return way.turn - at <= TURN_EARLY

## Where the car is over the next `far` meters, `shift` meters over: {poses, dist: how many meters on
## each is, turn: meters to where it turns off, INF if that is further}. It ends there. `pose` is where
## it starts, as _next_pose() has it, if that isn't here.
func _way(shift: float, far: float, pose := {}) -> Dictionary:
	var out := {"poses": [], "dist": [], "turn": INF, "touched": null}
	var pts: PackedVector2Array = pose.get("pts", path)
	var hw: float = pose.get("hw", half_width)
	var seg: int = pose.get("seg", _seg)
	var dir: int = pose.get("dir", _dir)
	var t: float = pose.get("t", _t if pose.is_empty() else 0.0)
	var gone := 0.0
	var planned := not pose.is_empty()  # where it goes from that street isn't known yet
	while true:
		var a := pts[seg] if dir == 1 else pts[seg + 1]
		var b := pts[seg + 1] if dir == 1 else pts[seg]
		var way := (b - a).normalized()
		var from := a + Vector2(-way.y, way.x) * (lane_of(hw) - shift)
		var basis_there := Basis(Vector3.UP, atan2(way.x, way.y))
		var size := a.distance_to(b)
		var last := false
		while not last and gone <= far:
			last = t >= size
			var p := from + way * minf(t, size)
			out.poses.append(Transform3D(basis_there, Vector3(p.x, 0.08, p.y)))
			out.dist.append(gone)
			var step := minf(0.5, maxf(size - t, 0.0))
			t += step
			gone += step
		if not last:
			gone += size - t
		if gone > far + TURN_EARLY:
			return out
		seg += dir
		if seg < 0 or seg >= pts.size() - 1:
			var o: Array = _plan.get("opt", [])
			if o.is_empty() or planned:
				out.turn = gone if not planned else INF
				return out
			planned = true
			shift = _carried(shift, hw, o[0].w * 0.5)
			pts = o[0].pts
			hw = o[0].w * 0.5
			dir = o[1]
			seg = o[2]
		if way.dot(((pts[seg + 1] - pts[seg]) * dir).normalized()) < TURN:
			out.turn = gone
			return out
		t = 0.0
	return out

## How many meters on the way comes nearer than `gap` to one of `cars`, INF if it doesn't. Notes which
## (way.touched). One it is that near to already only counts where the way leads closer.
func _first_touch(way: Dictionary, cars: Array, gap: float, from_here := true) -> float:
	var near := {}
	for c: Node3D in cars:
		near[c] = c.global_position.distance_to(global_position) - 0.01 if from_here and _within(c.global_transform, global_transform, gap) else INF
	for i in way.poses.size():
		for c: Node3D in cars:
			var there := Transform3D(c.global_basis, Vector3(c.global_position.x, 0.08, c.global_position.z))
			if _within(there, way.poses[i], gap) and there.origin.distance_to(way.poses[i].origin) < near[c]:
				way.touched = c
				return way.dist[i]
	return INF

## Whether nothing that stays where it is stands there: a wall, a parked car.
func _fits(there: Transform3D) -> bool:
	return _is_free_at(there, LENGTH, 1 | 4 | 16, _cars())

## Whether another car faces this one, so that the two have to pass each other.
func _meets(c: Node3D, fwd: Vector3) -> bool:
	return c.global_basis.z.dot(fwd) < -0.85

## Whether this car stands in front of the player's, so that they may be waiting for it.
func _in_front_of(theirs: Node3D) -> bool:
	var to := theirs.global_transform.affine_inverse() * global_position
	return to.z > 0.0 and to.z < 10.0 and absf(to.x) < 3.6

## How far to the side of this car's line the middle of another can be with some of it still in
## the way: further the more it stands across.
static func _reach_across(c: Node3D, fwd: Vector3) -> float:
	var along := absf(c.global_basis.z.dot(fwd))
	return maxf(2.2, 1.05 + along * 0.95 + sqrt(maxf(1.0 - along * along, 0.0)) * LENGTH * 0.5)

## Which of two cars lets the other go first where their ways cross or run together: the one
## behind if they go the same way, or else the younger. The player's always goes first, except
## before a car in front of it.
func _goes_after(c: Node3D, fwd: Vector3) -> bool:
	var ahead := (c.global_position - global_position).dot(fwd)
	if c.global_basis.z.dot(fwd) > 0.7 and absf(ahead) > 0.3:
		return ahead > 0.0
	return not c.is_in_group("traffic") or get_instance_id() > c.get_instance_id()

## Whether this car stops for one that drives across its way or into its lane: because the other
## goes first, or because it is too close for only one of them to brake.
func _lets_through(c: Node3D, going: Vector3, fwd: Vector3) -> bool:
	var soon := _would_meet(c, going, fwd)
	return soon < INF and (_goes_after(c, fwd) or (soon <= 0.5 and c.global_basis.z.dot(fwd) < 0.7))

## Whether two cars standing there would be less than `gap` metres (at most 0.4) apart.
static func _within(a: Transform3D, b: Transform3D, gap: float) -> bool:
	return a.origin.distance_squared_to(b.origin) < 28.0 and Pursuit.footprint_gap(a, b) < gap

## Seconds until this car and one that drives across its way, or into its lane at a slant, run
## into each other, looking a second or so ahead. INF if they don't.
func _would_meet(c: Node3D, going: Vector3, fwd: Vector3) -> float:
	if going.length() < 0.5 or absf(c.global_position.y - global_position.y) > OVER \
			or c.global_position.distance_to(global_position) > 24.0 or going.normalized().dot(fwd) < -0.85:
		return INF
	var mine := Basis(Vector3.UP, atan2(fwd.x, fwd.z))
	for k in range(1, 6):
		var soon := k * 0.25
		if _within(Transform3D(c.global_basis, c.global_position + going * soon),
				Transform3D(mine, global_position + fwd * maxf(_speed, 3.0) * soon), 0.3):
			return soon if Pursuit.footprint_gap(c.global_transform, global_transform) > 0.0 else INF
	return INF

## Cars that come to a corner from different sides can each end up waiting for another. One that
## has stood for a while, for a car that stands too, creeps on for as long as there is room.
func _gets_past(c: Node3D, fwd: Vector3) -> bool:
	if not _past.has(c) and (_stood < CROSS_WAIT or c._stood < CROSS_WAIT):
		return false
	if c._speed > 0.5 or c.global_basis.z.dot(fwd) > 0.7 or not _clear_of(c, fwd):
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
	return to.dot(fwd) > 0.5 and to.dot(fwd) < look_ahead(_speed) and absf(to.cross(fwd)) < _reach_across(c, Vector3(fwd.x, 0.0, fwd.y))

## Where the car comes out when it goes on from the end of this segment, onto the next one or
## onto the street it picked: {at: in the middle of the street, way, and the stretch: pts, hw, seg, dir}.
func _next_pose() -> Dictionary:
	var pts := path
	var hw := half_width
	var seg := _seg + _dir
	var dir := _dir
	if seg < 0 or seg >= path.size() - 1:
		var o: Array = _plan.get("opt", [])
		if o.is_empty():
			seg = _seg
			dir = -_dir
		else:
			pts = o[0].pts
			hw = o[0].w * 0.5
			dir = o[1]
			seg = o[2]
	var a := pts[seg] if dir == 1 else pts[seg + 1]
	var way := ((pts[seg + 1] - pts[seg]) * dir).normalized()
	return {"at": a, "way": way, "hw": hw, "pts": pts, "seg": seg, "dir": dir}

## A car's place `shift` meters over in its lane, at such a pose.
static func _placed(pose: Dictionary, shift: float) -> Transform3D:
	var p: Vector2 = pose.at + Vector2(-pose.way.y, pose.way.x) * (lane_of(pose.hw) - shift)
	return Transform3D(Basis(Vector3.UP, atan2(pose.way.x, pose.way.y)), Vector3(p.x, 0.08, p.y))

## Metres the car still needs to stop, and a little more.
func _stop_in() -> float:
	return 0.5 + _speed * _speed / 28.0 + _speed * 0.1

## Whether the car turns off at the end of this stretch.
func _turns_off() -> bool:
	var e := seg_ends()
	return (e[1] - e[0]).normalized().dot(_next_pose().way) < TURN

## How far over the car can be put down at such a pose, clear of the cars left there: in its lane if
## there is room, or else the least there is. INF if there is none.
func _shift_at(pose: Dictionary, far: float) -> float:
	var near := _left_cars().filter(func(c): return c.global_position.y - global_position.y <= OVER and Vector2(c.global_position.x, c.global_position.z).distance_to(pose.at) < 16.0)
	if near.is_empty():
		return 0.0
	for shift in [0.0] + _shifts(pose.hw):
		var way := _way(shift, far, pose)
		if _first_touch(way, near, PASS_LEAST if shift == 0.0 else PASS_GAP - 0.1, false) == INF \
				and (shift == 0.0 or _fits(way.poses[0])):
			return shift
	return INF

## Turning round there it would sweep over another car: then it turns in one go.
func _turned(there: Transform3D) -> void:
	var others := get_tree().get_nodes_in_group("traffic") + get_tree().get_nodes_in_group("drivable")
	var want := there.basis.get_euler().y
	for c: Node3D in others:
		if c == self or c.global_position.distance_to(there.origin) > 6.0:
			continue
		var yaw := rotation.y
		for step in 10:  # as _apply() turns it
			yaw = lerp_angle(yaw, want, 0.25)
			var on: Vector3 = there.origin + there.basis.z * _speed * step / 60.0
			if _within(c.global_transform, Transform3D(Basis(Vector3.UP, yaw), on), 0.1):
				rotation.y = want
				return

## Whether there is a car where this one comes out round the corner, or one about to be.
func _corner_taken() -> bool:
	var pose := _next_pose()
	var e := seg_ends()
	var fwd: Vector2 = (e[1] - e[0]).normalized()
	_next_shift = _carried(_lane_shift, half_width, pose.hw)
	if fwd.dot(pose.way) < TURN:
		_next_shift = _shift_at(pose, _stop_in())
		if _next_shift == INF:
			return true  # a car left there
	var there := _placed(pose, _next_shift)
	var end: Vector2 = e[1] + Vector2(-fwd.y, fwd.x) * (lane_of(half_width) - _lane_shift)
	if fwd.dot(pose.way) > 0.97 and end.distance_to(Vector2(there.origin.x, there.origin.z)) < 1.0:
		return false  # only a bend
	var yaw := there.basis
	var others := get_tree().get_nodes_in_group("traffic")
	var theirs = player.get("vehicle") if player != null and is_instance_valid(player) else null
	if theirs != null and is_instance_valid(theirs):
		others.append(theirs)
	for c: Node3D in others:
		if c == self or c.global_position.distance_to(there.origin) > 18.0:
			continue
		var going: Vector3 = c.velocity if c == theirs else c.global_basis.z * c._speed
		# Up against each other already: only if it gets further from it by going on.
		var apart := Pursuit.footprint_gap(c.global_transform, global_transform) <= 0.0 \
				and c.global_position.distance_to(there.origin) > c.global_position.distance_to(global_position)
		for soon in [0.0, 0.2, 0.4, 0.6, 0.8]:
			var on := Transform3D(c.global_basis, c.global_position + going * soon)
			# It drives on from there: as far as it takes to stop, for one that stands.
			var far := minf(maxf(_speed, 3.0) * soon, INF if going.length() >= 0.5 else 0.5 + _speed * _speed / 28.0)
			var me := Transform3D(yaw, there.origin + yaw.z * far)
			if not apart and _within(on, me, 0.4):
				var standing := going.length() < 0.5
				_knot = _knot or (standing and (c.global_basis.z.dot(yaw.z) < 0.7
						or (_in_front_of(c) if c == theirs else c._asks or c._at_corner or c._waits_for(self))))
				return true
	return false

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

## Whether the car can go a little further over (`way` meters to the right, or to the left): no wall,
## car or person there. The one it moves over for doesn't count,
## nor do those in `but`.
func _room_aside(way: float, but := []) -> bool:
	return _is_free(0.0, clampf(way, -0.3, 0.3), LENGTH, _but(way, but))

## What doesn't count when it moves over that way: `but`, and the car it passes, if that takes it away from it.
func _but(way: float, but: Array) -> Array:
	var away: bool = _passing != null and way * (_passing.global_position - global_position).dot(global_basis.x) > 0.0
	return but.map(func(c): return c.get_rid()) + ([_passing.get_rid()] if away else [])

## Whether it is clear there too as far on as the car still goes before it stands, so that it doesn't
## drive into something while it moves over. Those in traffic have rules of their own (_blocker).
func _room_over(way: float) -> bool:
	var far := _still_goes()
	return far < 0.1 or _is_free((LENGTH + far) * 0.5, clampf(way, -0.3, 0.3), far, _but(way, get_tree().get_nodes_in_group("traffic")))

## Moves the car over some of the way to `shift_to`. Returns whether there was room for it. One that
## stands may have something right before its nose: the left car it is going to pass, or what it
## stopped for while it was out of its lane. That doesn't count: only what is right beside it does, and
## people, parked cars and walls in the lane it goes back to.
func _slide(shift_to: float, delta: float) -> bool:
	if absf(shift_to - _lane_shift) > 0.001:
		var back := absf(shift_to) < absf(_lane_shift)
		var stands := _speed < 0.1 and (back or (shift_to != 0.0 and shift_to == _swerve))
		if not _room_aside(_lane_shift - shift_to) or not (stands or _room_over(_lane_shift - shift_to)) \
				or (back and not _lane_ahead_free(_lane_shift - shift_to)):
			return false
		_lane_shift = move_toward(_lane_shift, shift_to, SWERVE_RATE * delta)
	return true

## Whether a car comes the other way where this one would move over to: that one goes first. One
## that stands there for long doesn't count, as it may be waiting for this one.
func _oncoming() -> bool:
	if _held_by_car > ONCOMING_WAIT:
		return false
	var others := get_tree().get_nodes_in_group("traffic")
	if player != null and is_instance_valid(player) and player.get("vehicle") != null:
		others.append(player.vehicle)
	var e := seg_ends()
	var fwd := Vector3(e[1].x - e[0].x, 0.0, e[1].y - e[0].y).normalized()
	for c: Node3D in others:
		var to := c.global_position - global_position
		var side := to.dot(Vector3(-fwd.z, 0.0, fwd.x)) + _swerve - _lane_shift
		if c != self and not _passes(c) and c.global_basis.z.dot(fwd) < -TURN and to.dot(fwd) > 0.0 \
				and to.dot(fwd) < ONCOMING and absf(to.y) < OVER and absf(side) < MEET:
			return true
	return false

## Out of its lane, whether the road just ahead is clear of what doesn't stand in a lane: parked
## cars, people, walls. The cars on the road have rules of their own (_blocker).
func _room_ahead() -> bool:
	var far := _still_goes()
	return far < 0.1 or _is_free((LENGTH + far) * 0.5, 0.0, far, _cars())

## How many meters of its line the car needs to stop, and a little more: no further than it goes that way.
func _still_goes() -> float:
	var far := 1.0 + _speed * _speed / 28.0 + _speed * 0.1
	return minf(far, _to_corner_of_segment()) if _turns_off() else far

## Whether nobody stands in the next metres of the lane the car goes back to, `right` of here.
func _lane_ahead_free(right: float) -> bool:
	return _is_free(LENGTH * 0.5 + 3.0, right, 6.0, _cars())

func _cars() -> Array:
	var cars := []
	for group in ["traffic", "drivable"]:
		for c in get_tree().get_nodes_in_group(group):
			if c is CollisionObject3D:
				cars.append(c.get_rid())
	return cars

func _room_behind(far := 1.0) -> bool:
	return _is_free(-LENGTH * 0.5 - 0.1 - far * 0.5, 0.0, far, [])

## Whether nothing solid is in a box `long` metres long and as wide as the car, its middle that
## far ahead of the car's and to the right of it.
func _is_free(ahead: float, right: float, long: float, but: Array) -> bool:
	var e := seg_ends()
	var fwd: Vector2 = (e[1] - e[0]).normalized()
	var p := Vector2(global_position.x, global_position.z) + fwd * ahead + Vector2(-fwd.y, fwd.x) * right
	var there := Transform3D(Basis(Vector3.UP, atan2(fwd.x, fwd.y)), Vector3(p.x, 0.0, p.y))
	return _is_free_at(there, long, 1 | 2 | 4 | 16, but)  # the world and traffic, people, parked cars, the FDR's middle wall

func _is_free_at(there: Transform3D, long: float, mask: int, but: Array) -> bool:
	var box := BoxShape3D.new()
	box.size = Vector3(1.9, 1.0, long)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(there.basis, Vector3(there.origin.x, 0.8, there.origin.z))
	q.collision_mask = mask
	var skip: Array[RID] = [get_rid()]
	skip.append_array(but)
	q.exclude = skip
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

## Untangles cars that all wait for each other. One that has stood in a knot for a few seconds,
## not the same number for each, backs up along its lane as far as there is room and then
## leaves the others some time to go. With a car behind it, that one is to do it. Returns
## whether the car is busy with it.
func _untangle(delta: float) -> bool:
	if _back > 0.0:
		var step := BACK_SPEED * delta
		if _crossed_behind():
			return true  # one that drives past behind it first
		if _t - step < -BACK_OVER or not _room_behind():
			_asks = _back > 1.0 and _t - step >= -BACK_OVER  # not far enough: the one behind it too
			_back = 0.0
			_rest = BACK_REST
		else:
			_t -= step
			_back -= step
			_backed += step
			if _back <= 0.0 and _backed < BACK_FAR and _across_a_way():
				_back = 0.5
			if _back <= 0.0:
				_rest = BACK_REST
			_apply()
		return true
	if _rest > 0.0:
		_rest -= delta
		_slide(0.0, delta)  # out of the way of those coming the other way
		_apply()
		if _rest <= 0.0 and _rest_more > 0.0 and _still_a_knot():
			_rest = 0.5
			_rest_more -= 0.5
		return true
	_asks = _asks and _stood > 0.0
	if _knot and _stood > _patience and (_stood > BACK_SOON or not _another_makes_room()):
		_patience = _stood + 0.5
		_asks = not (_t > BACK_MIN - BACK_OVER and _room_behind(BACK_MIN))
		if not _asks:
			_back = BACK_UP
			_hemmed = false  # it is looked at again once the car has made room
			_backed = 0.0
			_rest_more = BACK_LONG
			_stood = 0.0
			_patience = BACK_WAIT * (1.0 + _rng.randf())
			return true
	elif _stood == 0.0:
		_patience = maxf(minf(_patience, BACK_WAIT * 2.0), BACK_WAIT)
	return false

## Whether this car stands across the way of one that waits for it.
func _across_a_way() -> bool:
	for c in get_tree().get_nodes_in_group("traffic"):
		if c != self and c._speed < 0.3 and c.global_position.distance_to(global_position) < 14.0 \
				and absf(c.global_basis.z.dot(global_basis.z)) < 0.7 and c._waits_for(self):
			return true
	return false

## Whether a car on its way past would run into this one if it backed up further.
func _crossed_behind() -> bool:
	var back := Transform3D(global_basis, global_position - global_basis.z * 1.5)
	for c in get_tree().get_nodes_in_group("traffic"):
		if c == self or c._speed < 0.5 or c.global_position.distance_to(global_position) > 18.0:
			continue
		for soon in [0.3, 0.6, 0.9, 1.2]:
			if _within(Transform3D(c.global_basis, c.global_position + c.global_basis.z * c._speed * soon), back, 0.3):
				return true
	return false

## Whether a car ahead of this one, or beside it, still stands in the knot it backed out of.
func _still_a_knot() -> bool:
	for c in get_tree().get_nodes_in_group("traffic"):
		if c != self and c._knot and c._speed < 0.3 and c._back <= 0.0 and c._rest <= 0.0:
			var to: Vector3 = c.global_position - global_position
			if to.length() < 12.0 and to.dot(global_basis.z) > 0.0:
				return true
	return false

## Held up at the end of its street, a car takes another one from there, if there is room on it.
func _turn_elsewhere() -> void:
	if _seg + _dir >= 0 and _seg + _dir < path.size() - 1:
		return
	var was := _plan
	for i in 4:
		_plan = _pick_next()
		if not _corner_taken():
			return
	_plan = was

## Whether a car close by is backing up already: one at a time.
func _another_makes_room() -> bool:
	for c in get_tree().get_nodes_in_group("traffic"):
		if c != self and (c._back > 0.0 or c._rest > 0.0) and c.global_position.distance_to(global_position) < 14.0:
			return true
	return false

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

## Metres left to the end of this stretch of the street.
func _to_corner_of_segment() -> float:
	var e := seg_ends()
	return e[0].distance_to(e[1]) - _t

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

## Metres driven on this OSM way.
func _from_corner() -> float:
	var out := _t
	var s := _seg - _dir
	while s >= 0 and s < path.size() - 1:
		out += path[s].distance_to(path[s + 1])
		s -= _dir
	return out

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
	if flat_t >= 0.0 and _with_a_flat(delta):
		return
	_knot = false
	_passing = null
	var blocker := _blocker()
	_at_corner = blocker == BLOCK_NONE and minf(_to_corner_of_segment(), _turn_at - _t) < 0.3 and _corner_taken()
	if _at_corner:
		blocker = BLOCK_TRAFFIC
		if _stood > TURN_ELSE and Engine.get_physics_frames() % 20 == 0 and network.size() > 0:
			_turn_elsewhere()
	if blocker == BLOCK_NONE and absf(_lane_shift) > 0.05 and not _room_ahead():
		blocker = BLOCK_TRAFFIC
	var in_car: bool = blocker == BLOCK_PLAYER and player.get("vehicle") != null
	_knot = _knot or _hemmed
	_stood = _stood + delta if (blocker == BLOCK_TRAFFIC or in_car or _hemmed) and _speed < 0.1 else 0.0
	_held_t = 0.0 if _speed > 3.0 else _held_t + delta if blocker != BLOCK_NONE and (blocker != BLOCK_PLAYER or in_car) else _held_t
	if _untangle(delta):
		_speed = 0.0
		return
	# A car left in the lane: wait a moment, then move over, and once clear of it pass it.
	_held_by_car = _held_by_car + delta if blocker == BLOCK_PARKED else 0.0
	var over := _passing != null and (absf(_lane_shift) > 0.01 or (_held_by_car >= SWERVE_WAIT and not _oncoming()))
	var shift_to := _swerve if over else clampf(_aside, -MEET_ASIDE, MEET_ASIDE) if flat_t < 0.0 else -Tires.ASIDE
	_hemmed = not _slide(shift_to, delta) and blocker == BLOCK_PARKED \
			and _room_aside(_lane_shift - shift_to, get_tree().get_nodes_in_group("traffic"))
	var target := 0.0 if blocker != BLOCK_NONE else speed_on(street)
	if _tight:
		target = minf(target, MEET_CRAWL)
	if flat_t >= 0.0:
		target = minf(target, Tires.LIMP)
	if not Spray.now.is_empty():  # an open hydrant: slowly through the water, whoever may be in it
		target = minf(target, Spray.limit(Vector2(global_position.x, global_position.z), Vector2(global_basis.z.x, global_basis.z.z)))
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
	while _t > minf(seg_len, _turn_at):
		if _plan.is_empty() and network.size() > 0 and (_seg + _dir < 0 or _seg + _dir >= path.size() - 1):
			_plan = _pick_next()
		if _corner_taken():
			_t = minf(seg_len, _turn_at)
			_speed = 0.0
			break
		_turned(_placed(_next_pose(), _next_shift))
		_lane_shift = _next_shift
		if not _turns_off():
			_swerve = _carried(_swerve, half_width, _next_pose().hw)
		_t = maxf(_t - seg_len, 0.0)
		_turn_at = INF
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
	var round_there := INF
	if not Outline.within(bounds, here) and _t > 1.0 and _heading_out(e, here):
		var back: Vector2 = (e[0] - e[1]).normalized()
		var pose := {"at": e[1] + back * maxf(seg_len - _t, 0.0), "way": back, "hw": half_width, "pts": path, "seg": _seg, "dir": -_dir, "t": maxf(seg_len - _t, 0.0)}
		round_there = _shift_at(pose, _stop_in()) if allows(street, -_dir) else 0.0  # further on if a car is left there
		if round_there < INF:
			_turned(_placed(pose, round_there))
			_lane_shift = round_there
	if round_there < INF:
		# Past the edge of the city: U-turn in place, back the way we came. Once turned,
		# the car heads back in, so this doesn't fire again while it is still outside.
		if allows(street, -_dir):
			_t = maxf(seg_len - _t, 0.0)
		_turn_back()
		_plan = {}  # the corner it was heading for is behind it now
	_apply()
	if _engine:
		_engine.pitch_scale = 0.7 + 0.5 * clampf(_speed / CRUISE, 0.0, 2.0)
