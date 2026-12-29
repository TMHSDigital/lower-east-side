extends CharacterBody3D
## A car the player drives: taken from the curb (car_target.gd), carjacked from traffic
## (traffic_car.gd), or left where the player got out. Arcade handling: grip with a mild
## drift, a handbrake turn, collisions that slide along walls instead of stopping dead.
## Knocks lower `health`, which makes it slower and slide more; below SMOKE_AT it smokes,
## at 0 it is a wreck that will not drive and has to be left.
##
## A custom kinematic body, not a VehicleBody3D: the handling is a few lines of maths
## per physics step, so it is the same at 60 Hz in a headless test as on screen, never
## bounces on wheel rays or tunnels through a facade, and slides along walls (the
## forgiving collisions the design asks for). It cannot tip over by itself; anything
## that leaves it on its side or roof (a future ramp or blast, a debug pose) is put
## back on its wheels after FLIP_TIME. Parked at the curb with no driver it holds the
## handbrake; far from the player and empty it is recycled.
##
## Layers: on the world layer (1), so the player, walls checks and shots meet it; it
## collides with the world and with parked cars (PARKED_LAYER). People (layer 2) are
## run into by a footprint check each step, not by physics.

signal wrecked
signal recycled
signal jolted(hard: float)  # a knock of `hard` m/s, for the camera

const Ground := preload("res://scripts/world/ground.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const Cars := preload("res://scripts/cars.gd")
const Outline := preload("res://scripts/world/outline.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Placement := preload("res://scripts/placement.gd")
const Solid := preload("res://scripts/world/solid.gd")
const CarBody := preload("res://scripts/vehicles/car_body.gd")
const CrashFx := preload("res://scripts/vehicles/crash_fx.gd")
const Tires := preload("res://scripts/vehicles/tires.gd")  # what a flat one does

const LENGTH := 4.8
const WIDTH := 1.9
const HEIGHT := 1.4
const PARKED_LAYER := 4  # the parked cars that can be taken (car_target.gd)
const DRESSED := 32  # the parked cars and fences of world/dressing.gd (LAYER)
const PEOPLE_LAYER := 2
const ROLL_OVER := 0.4  # m/s: slower than this it stands
const Thrown := preload("res://scripts/thrown.gd")
const SOLID := 1 | PARKED_LAYER | DRESSED | Waterfront.LOW_WALL  # what stops a car
const MAX_SPEED := 28.0  # m/s, about 63 mph
const REVERSE_MAX := 8.0
const ACCEL := 9.5  # m/s² from a standstill, tapering to nothing at top speed
const BRAKE := 22.0
const ROLL := 1.0  # m/s² of rolling resistance
const COAST := 2.0  # extra slowing with the pedal up (engine braking)
const DRAG := 0.004  # air drag, per (m/s)²
const WHEELBASE := 2.7
const MAX_STEER := 0.6  # radians of front-wheel angle at a crawl...
const FAST_STEER := 0.14  # ...and at top speed, so the car stays drivable fast
const GRIP := 8.0  # how fast sideways slip dies away, per second: some drift, never ice
const HANDBRAKE_GRIP := 1.2
const TYRES := 14.0  # m/s² sideways the tyres hold: faster than that allows, the car runs wide
const SLIDE := 17.0  # m/s² at most by which a slide is caught again
const STEER_TIME := 0.13  # seconds from straight ahead to full lock
const GEARS := [8.0, 14.5, 21.0, 30.0]  # m/s each gear is good for, for the sound of the engine
const HANDBRAKE_TURN := 1.6  # the handbrake swings the back out: tighter turns
const HANDBRAKE_DRAG := 6.0
const MAX_HEALTH := 100.0
const SMOKE_AT := 40.0  # below this the engine smokes
const WORST_HANDLING := 0.55  # a nearly wrecked car's share of speed, pull and grip
const CRASH_SPEED := 4.0  # m/s straight into a wall before it does any damage
const CRASH_DAMAGE := 2.5  # health per m/s above that
const DENTS_FROM := CarBody.DENTS_FROM  # m/s: a knock this hard dents it...
const GLASS_FROM := 9.0  # ...and one this hard breaks glass
const FLIP_TIME := 3.0  # seconds on its side or roof before it is put back on its wheels
const STUCK_TIME := 1.0  # seconds with its middle inside a building before it is moved out
const HIT_SPEED := 5.0  # m/s: slower than this, a person is only bumped and runs
const BUMP_ASIDE := 2.4  # m/s the slow ones push whoever is in the way aside
const DODGE_SPEED := 10.0  # m/s: up to this, a walker in the way jumps aside in time
const RAM_DAMAGE := 2.5  # melee damage to a fighter per m/s
const RECYCLE_DIST := 200.0
const CURB_SEEN := 80.0  # and this far from the curb it was taken from, where it is parked again
const EXIT_SIDE := 1.75  # metres from the middle to where you stand after getting out
const EXIT_SEARCH := 4.0  # how far around the car a free spot is looked for
const NO_SPOT := Vector3(INF, INF, INF)
## Where the driver sits (car space, +Z forward, the driver on the left at +X); how far along is
## the model's own (Cars.MODELS), so seat() is the one to ask.
const SEAT := Vector3(0.38, 0.15, 0.35)

## The outline cars stay inside (world/outline.gd; main.gd sets it); empty for no edge.
static var edge := PackedVector2Array()
## The road grid (road_grid.gd), for getting a stuck or fallen car back onto a street.
static var roads = null
## How many times a car was moved out of a building this run (#100): the autotest wants none.
static var rescues := 0

var model: Node3D  # set before adding to the tree: the fitted model to show (a copy of the parked or traffic car's)
var health := MAX_HEALTH
var occupant: Node3D = null  # the driver, or null
var _left_by: Node3D = null  # who got out of it last, of their own will
var scripted := Callable()  # (car, delta) -> [throttle, steer, handbrake]: drives instead of the occupant (autotest, bench)
var origin: Node = null  # the parked car this was taken from; it comes back when this is recycled
var kept := false  # a job wants it (jobs/job_runner.gd): it stays where it is left, however far the player goes
var odometer := 0.0  # metres driven
var speed := 0.0  # signed forward speed, m/s
var braking := false
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _upside := 0.0
var _stuck := 0.0
var _stuck_check := 0
var _far_t := 0.0
var _hit := {}  # instance id -> seconds before that person can be hit again
var _visual: Node3D
var body: Node3D  # vehicles/car_body.gd: the model on its springs
var _steer := 0.0  # where the front wheels are, -1..1
var _gas := 0.0  # the pedal, for the sound
var _revs := 0.6
var _on_road := true
var _shot_at := 0  # bullets of the police, or a crew, that hit it lately...
var _shot_t := 0.0  # ...and seconds since the last
var _burst_t := INF  # seconds since a tire last burst
const CLEAR := 0.1  # a hand's width between the wheels' foot and the box that rests on the ground
var _drop := CLEAR  # how far above its place it is drawn: the box rests on the ground, the wheels must too
var _tick_from := Transform3D()
var _tick_to := Transform3D()
var _smoke: CPUParticles3D
var _engine: AudioStreamPlayer3D
var _skid: AudioStreamPlayer3D
var _light_mesh: MeshInstance3D
var _brake_mesh: MeshInstance3D
var _last_xz := Vector2.ZERO

# ---------------------------------------------------------------- plain functions

## How well a car with this much health drives, 1 when new down to WORST_HANDLING:
## it scales top speed, pull and grip.
static func handling_for(hp: float) -> float:
	return lerpf(WORST_HANDLING, 1.0, clampf(hp / MAX_HEALTH, 0.0, 1.0))

## Damage from hitting something at `into` m/s straight on: nothing for a nudge.
static func crash_damage(into: float) -> float:
	return maxf(0.0, into - CRASH_SPEED) * CRASH_DAMAGE

## `p` (map x, z) if it is inside `area`, else the nearest point that is.
static func inside_edge(p: Vector2, area: PackedVector2Array) -> Vector2:
	return Outline.nearest_within(area, p)

## The nearest point on a street centreline to p, from a road grid; p if there is none.
static func nearest_road_point(p: Vector2, grid) -> Vector2:
	if grid == null:
		return p
	var best := p
	var best_d := INF
	for r in grid.segs_in(Rect2(p - Vector2(40, 40), Vector2(80, 80))):
		var q := Geometry2D.get_closest_point_to_segment(p, r[0], r[1])
		var d := q.distance_to(p)
		if d < best_d:
			best_d = d
			best = q
	if best_d == INF:
		for r in grid.segs:
			var q := Geometry2D.get_closest_point_to_segment(p, r[0], r[1])
			if q.distance_to(p) < best_d:
				best_d = q.distance_to(p)
				best = q
	return best

## How high the engine turns at a speed: it climbs through each gear and drops at the change.
static func revs(at: float) -> float:
	var from := 0.0
	for g in GEARS.size():
		if at < GEARS[g] or g == GEARS.size() - 1:
			return lerpf(0.62 if g == 0 else 0.95 + 0.06 * g, 1.42 + 0.06 * g, clampf((at - from) / (GEARS[g] - from), 0.0, 1.0))
		from = GEARS[g]
	return 1.0

# ---------------------------------------------------------------- node

func _ready() -> void:
	add_to_group("drivable")
	collision_layer = 1
	collision_mask = SOLID
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)
	# At the engine's own 1 mm, a car that slides along a wall is now and then stopped dead, as if it
	# had hit it head-on. From 1 to 4 cm it slides on, and a real crash costs the same at any angle.
	safe_margin = 0.02
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(WIDTH, HEIGHT - CLEAR, LENGTH)
	cs.shape = box
	cs.position.y = CLEAR + safe_margin + box.size.y * 0.5  # it rests that much off the ground
	add_child(cs)
	_visual = Node3D.new()
	_visual.name = "Body"
	add_child(_visual)
	body = CarBody.new()
	_visual.add_child(body)
	if model == null:
		model = Cars.pick(Cars.PARKED)
	if model:
		if model.get_parent():
			model.get_parent().remove_child(model)
		body.setup(model)
	else:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(WIDTH, HEIGHT, LENGTH)
		mi.mesh = bm
		mi.position.y = HEIGHT * 0.5
		body.sprung.add_child(mi)
	var box_of := Art._aabb(_visual, Transform3D.IDENTITY)
	if box_of.size == Vector3.ZERO:
		box_of = AABB(Vector3(-WIDTH * 0.5, 0, -LENGTH * 0.5), Vector3(WIDTH, HEIGHT, LENGTH))
	_light_mesh = MeshInstance3D.new()
	_light_mesh.mesh = TrafficCar.car_lights(box_of, Cars.about(model))
	_light_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_light_mesh.visible = false
	body.sprung.add_child(_light_mesh)
	_brake_mesh = MeshInstance3D.new()
	var lamps := Cars.tail_lamps(model)
	_brake_mesh.mesh = lamps if lamps else TrafficCar.signal_meshes(box_of, Cars.about(model))[0]
	_brake_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_brake_mesh.visible = false
	body.sprung.add_child(_brake_mesh)
	_smoke = _make_smoke(box_of)
	body.sprung.add_child(_smoke)
	var s: AudioStream = Art.res(Art.SFX + "engine.ogg")
	if s:
		if s is AudioStreamOggVorbis:
			(s as AudioStreamOggVorbis).loop = true
		_engine = AudioStreamPlayer3D.new()
		_engine.stream = s
		_engine.unit_size = 6.0
		_engine.max_distance = 60.0
		_engine.volume_db = -14.0
		add_child(_engine)
	_tick_from = global_transform
	_tick_to = global_transform
	_last_xz = Vector2(global_position.x, global_position.z)

## Grey smoke from under the bonnet, thicker and darker as the car gets worse.
func _make_smoke(box: AABB) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Smoke"
	p.emitting = false
	p.amount = 30
	p.lifetime = 1.6
	p.preprocess = 1.6  # a puff that has yet to rise would show as a black ball
	p.position = Vector3(box.get_center().x, box.end.y - 0.15, box.end.z - 0.7)
	p.direction = Vector3(0, 1, 0)
	p.spread = 18.0
	p.initial_velocity_min = 1.2
	p.initial_velocity_max = 2.2
	p.gravity = Vector3(0, 0.6, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.4))
	grow.add_point(Vector2(1, 2.2))
	p.scale_amount_curve = grow
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	var puff := Gradient.new()  # a soft round puff: opaque in the middle, clear at the rim
	puff.set_color(0, Color(1, 1, 1, 1))
	puff.set_color(1, Color(1, 1, 1, 0))
	var tex := GradientTexture2D.new()
	tex.gradient = puff
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5, 0.0)
	tex.width = 32
	tex.height = 32
	mat.albedo_texture = tex
	quad.material = mat
	p.mesh = quad
	var fade := Gradient.new()
	fade.set_color(0, Color(0.55, 0.55, 0.55, 0.55))
	fade.set_color(1, Color(0.4, 0.4, 0.4, 0.0))
	p.color_ramp = fade
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p

func handling() -> float:
	return handling_for(health)

func is_wrecked() -> bool:
	return health <= 0.0

func smoking() -> bool:
	return health < SMOKE_AT

## True while standing on its wheels (not on its side or roof).
func upright() -> bool:
	return global_basis.y.normalized().dot(Vector3.UP) > 0.5

## Knocks `amount` off the car's health. At 0 it is wrecked: it stops for good and the
## driver is told to get out.
func take_damage(amount: float) -> void:
	if amount <= 0.0 or is_wrecked():
		return
	health = maxf(0.0, health - amount)
	_update_smoke()
	if is_wrecked():
		braking = false
		if _engine:
			_engine.stop()
		if occupant != null and occupant.is_in_group("player"):
			GameState.toast.emit("The car's wrecked. Get out.")
		wrecked.emit()

func _update_smoke() -> void:
	if _smoke == null:
		return
	_smoke.emitting = smoking()
	var worse := 1.0 - clampf(health / SMOKE_AT, 0.0, 1.0)  # 0 at the smoke line, 1 wrecked
	var mat := (_smoke.mesh as QuadMesh).material as StandardMaterial3D
	mat.albedo_color = Color(1, 1, 1, 0.6).lerp(Color(0.25, 0.25, 0.25, 1.0), worse)

## The player gets in: from now on the car takes their controls each physics step.
func occupy(driver: Node3D) -> void:
	occupant = driver
	_left_by = null
	_far_t = 0.0
	if _engine and not is_wrecked() and not _engine.playing:
		_engine.play()

## The driver gets out: returns where they stand, open ground beside the car (exit_spot),
## and the car is left empty. Returns NO_SPOT, keeping the driver in, if there is no room;
## with `force` (a bust, a knockout) somewhere is always found.
func vacate(force := false) -> Vector3:
	var spot := exit_spot()
	if spot == NO_SPOT and force:
		spot = _fallback_spot()
	if spot == NO_SPOT:
		return NO_SPOT
	_left_by = null if force else occupant  # what it still rolls into is their doing
	occupant = null
	scripted = Callable()
	braking = false
	if _engine:
		_engine.stop()
	return spot

## Where the driver would stand after getting out: by the door on the curb side if that
## is open ground, else the other side, else the nearest open spot within EXIT_SEARCH of
## the car. Never inside a building, a parked car, past a wall or outside the outline
## (`edge`). NO_SPOT if none.
func exit_spot() -> Vector3:
	var curb := curb_side()
	for s in [curb, -curb]:
		var p := door_spot(s)
		if spot_ok(p):
			return p
	return _search_spot(EXIT_SEARCH)

func seat() -> Vector3:
	return Vector3(SEAT.x, SEAT.y, Cars.about(model).seat)

## Where whoever got out by the door on this side stands, clear of it while it is open.
func door_spot(side: float) -> Vector3:
	var p := global_transform * Vector3(side * EXIT_SIDE, 0, body.door(side).back - 0.2)
	p.y = global_position.y
	return p

## Which side of the car is the curb: +1 (the driver's side, +X) or -1. The side whose
## pavement is off the street, by the road grid; the passenger's side if both or neither.
func curb_side() -> float:
	if roads == null:
		return -1.0
	var l := global_transform * Vector3(3.0, 0, 0)
	var r := global_transform * Vector3(-3.0, 0, 0)
	var l_road: bool = roads.on_road(Vector2(l.x, l.z), 0.0)
	var r_road: bool = roads.on_road(Vector2(r.x, r.z), 0.0)
	if l_road and not r_road:
		return -1.0
	if r_road and not l_road:
		return 1.0
	return -1.0

## True if whoever gets out can stand at p: open ground (_open_at), and no wall between
## the car and the spot.
func spot_ok(p: Vector3) -> bool:
	if not _open_at(p):
		return false
	var from := global_position + Vector3(0, 1.0, 0)
	var across := PhysicsRayQueryParameters3D.create(from, Vector3(p.x, from.y, p.z), SOLID, _own_bodies())
	return get_world_3d().direct_space_state.intersect_ray(across).is_empty()

## The car's body and its driver's, for lookups that leave them out.
func _own_bodies() -> Array[RID]:
	var own: Array[RID] = [get_rid()]
	if occupant is CollisionObject3D:
		own.append((occupant as CollisionObject3D).get_rid())
	return own

## True if a person can stand at p: inside the outline (outside it the player is pulled
## back to the line, which can be where this car is), nothing built over it, and no
## wall, car or parked car where their body would be. This car isn't looked at.
func _open_at(p: Vector3) -> bool:
	if not is_inside_tree() or not Outline.within(edge, Vector2(p.x, p.z)):
		return false
	var space := get_world_3d().direct_space_state
	var skip := _own_bodies()
	var down := PhysicsRayQueryParameters3D.create(Vector3(p.x, 150, p.z), Vector3(p.x, -1, p.z), SOLID, skip)
	var hit := space.intersect_ray(down)
	if not hit.is_empty() and hit.position.y >= 0.5:
		return false
	var shape := CapsuleShape3D.new()
	shape.radius = 0.35
	shape.height = 1.7
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.transform = Transform3D(Basis(), Vector3(p.x, 0.15 + 0.85, p.z))
	q.collision_mask = SOLID | Solid.LAYER
	q.exclude = skip
	return space.intersect_shape(q, 1).is_empty()

## The nearest spot `from_r` to `radius` metres off the car, outside its footprint, that
## passes `test` (spot -> bool; spot_ok if none is given).
func _search_spot(radius: float, test := spot_ok, from_r := 1.5) -> Vector3:
	var r := from_r
	while r <= radius + 0.01:
		for i in 16:
			var a := TAU * i / 16.0
			var local := Vector3(sin(a) * (WIDTH * 0.5 + r), 0, cos(a) * (LENGTH * 0.5 + r))
			var p := global_transform * local
			p.y = global_position.y
			if test.call(p):
				return p
		r += 0.5
	return NO_SPOT

## For a forced exit with nowhere near to stand: further out, then the nearest street,
## then open ground past the walls. Always inside the outline and clear of the car.
func _fallback_spot() -> Vector3:
	var p := _search_spot(10.0)
	if p != NO_SPOT:
		return p
	var at := Vector2(global_position.x, global_position.z)
	if roads != null and not roads.segs.is_empty():
		p = _on_ground(nearest_road_point(at, roads))
		if _in_edge_and_clear(p):
			return p
		# That one is under the car or past the edge: the nearest open bit of any street.
		var best_d := INF
		var best := NO_SPOT
		for r in roads.segs:
			var n := maxi(1, int(r[0].distance_to(r[1]) / 4.0))
			for k in n + 1:
				var c: Vector2 = r[0].lerp(r[1], float(k) / n)
				var d := c.distance_squared_to(at)
				if d < best_d and _in_edge_and_clear(_on_ground(c)) and _open_at(_on_ground(c)):
					best_d = d
					best = _on_ground(c)
		if best != NO_SPOT:
			return best
	p = _search_spot(60.0, _open_at, 10.5)
	return p if p != NO_SPOT else _search_spot(10.0, _in_edge_and_clear)

func _on_ground(p: Vector2) -> Vector3:
	return Vector3(p.x, maxf(global_position.y, 0.0), p.y)

## True if p is inside the outline and someone standing there doesn't touch the car.
func _in_edge_and_clear(p: Vector3) -> bool:
	var local := global_transform.affine_inverse() * p
	return Outline.within(edge, Vector2(p.x, p.z)) \
		and (absf(local.x) > WIDTH * 0.5 + 0.35 or absf(local.z) > LENGTH * 0.5 + 0.35)

## The transform to draw the car with this frame, between the last two physics steps.
func drawn_transform() -> Transform3D:
	if not global_transform.is_equal_approx(_tick_to):
		_tick_from = global_transform
		_tick_to = global_transform
	return _tick_from.interpolate_with(_tick_to, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))

## ...and as it is seen, on a roadway that lies lower than the physics' ground.
func seen_transform() -> Transform3D:
	return drawn_transform().translated(Vector3(0, _drop, 0))

func _end_tick() -> void:
	var now := global_transform
	_tick_from = _tick_to if now.origin.distance_to(_tick_to.origin) < 3.0 else now
	_tick_to = now

func _process(delta: float) -> void:
	if _visual:
		_drop = move_toward(_drop, CLEAR + Ground.height_at(Vector2(global_position.x, global_position.z)) if is_on_floor() else _drop, delta * 0.9)
		_visual.transform = global_transform.affine_inverse() * seen_transform()
	var night := TrafficCar.lit > 0.01
	if _light_mesh:
		_light_mesh.visible = night and occupant != null and not is_wrecked()
		_light_mesh.set_surface_override_material(1, TrafficCar.light_materials()[3] if braking and night else null)
	if _brake_mesh:
		_brake_mesh.visible = braking and not night
	if _engine and _engine.playing:
		_revs = lerpf(_revs, revs(absf(speed)) + 0.1 * _gas, 1.0 - exp(-9.0 * delta))
		_engine.pitch_scale = _revs
		_engine.volume_db = lerpf(-9.0, -4.0, _gas) if occupant != null else -14.0

## The controls this step: the script's, else the driver's, else the parked handbrake.
func _controls(delta: float) -> Array:
	if occupant != null and scripted.is_valid():
		return scripted.call(self, delta)
	if occupant != null and occupant.has_method("drive_controls"):
		return occupant.drive_controls()
	return [0.0, 0.0, true]

func _physics_process(delta: float) -> void:
	for id in _hit.keys():
		_hit[id] -= delta
		if _hit[id] <= 0.0:
			_hit.erase(id)
	var c := _controls(delta)
	_shot_t += delta
	_burst_t += delta
	drive_input(float(c[0]), float(c[1]), bool(c[2]), delta)
	_end_tick()
	_recycle_check(delta)

## One physics step of driving. throttle -1..1 (gas forward, below 0 brakes then
## reverses), steer -1 (left) .. 1 (right), handbrake held or not. Moves the car, runs
## its knocks, people and the map's edge, and carries the driver along.
func drive_input(throttle: float, steer: float, handbrake: bool, delta: float) -> void:
	throttle = clampf(throttle, -1.0, 1.0)
	steer = clampf(steer, -1.0, 1.0)
	if is_wrecked():
		throttle = 0.0
		steer = 0.0
		handbrake = true
	if not upright():
		_upside += delta
		if _upside >= FLIP_TIME:
			right_up()
		else:
			velocity.y -= _gravity * delta
			velocity.x *= 0.95
			velocity.z *= 0.95
			move_and_slide()
		_after_move(delta)
		return
	_upside = 0.0
	var fwd := global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var side := Vector3(fwd.z, 0, -fwd.x)  # the car's +X, its left
	var flat := Vector3(velocity.x, 0, velocity.z)
	var vf := flat.dot(fwd)
	var vs := flat.dot(side)
	var h := handling()
	var flats: int = body.flats()
	var top := MAX_SPEED * h * Tires.share(Tires.TOP, flats)
	var pull_of := h if flats == 0 else maxf(h * Tires.share(Tires.PULL, flats), Tires.LEAST_PULL)
	var brakes := BRAKE * Tires.share(Tires.BRAKES, flats)
	if throttle > 0.0:
		if vf < -0.5:
			vf = move_toward(vf, 0.0, brakes * throttle * delta)
		else:
			var pull := 1.0 - clampf(vf / top, 0.0, 1.0) * clampf(vf / top, 0.0, 1.0)
			vf = minf(vf + ACCEL * pull_of * throttle * pull * delta, maxf(top, vf))
	elif throttle < 0.0:
		if vf > 0.5:
			vf = move_toward(vf, 0.0, brakes * -throttle * delta)
		else:
			vf = maxf(vf - ACCEL * 0.6 * pull_of / h * -throttle * delta, -REVERSE_MAX * h)
	var resist := ROLL + DRAG * vf * vf
	if flats > 0:
		resist += Tires.DRAG * flats + (Tires.TOO_FAST if vf > top else 0.0)
	if throttle == 0.0:
		resist += COAST
	if handbrake:
		resist += HANDBRAKE_DRAG
	vf = move_toward(vf, 0.0, resist * delta)
	braking = (throttle < 0.0 and vf > 0.5) or (throttle > 0.0 and vf < -0.5) or (handbrake and absf(vf) > 0.5)
	# Steering: a bicycle model, with less lock the faster you go; reversing turns the
	# other way, as a real car does. The handbrake lets the back swing out.
	_steer = move_toward(_steer, steer, delta / STEER_TIME)
	_gas = maxf(throttle, 0.0) if vf > -0.5 else maxf(-throttle, 0.0)
	var lock := lerpf(MAX_STEER, FAST_STEER, clampf(absf(vf) / MAX_SPEED, 0.0, 1.0))
	lock *= _steer if flats == 0 else clampf(_steer + Tires.pulls(body.tires) * clampf(absf(vf) / Tires.SIDE_FROM, 0.0, 1.0), -1.0, 1.0)
	var yaw_rate := -vf * tan(lock) / WHEELBASE
	# The tyres only hold so much: too fast into a corner, the front runs wide, squealing.
	var hold := TYRES * lerpf(0.75, 1.0, h) * Tires.share(Tires.HOLD, flats)
	var asked := absf(vf * yaw_rate)
	if asked > hold:
		yaw_rate *= hold / asked
	if handbrake and absf(vf) > 3.0:
		yaw_rate *= HANDBRAKE_TURN
	var moving := fwd * vf + side * vs  # the way the car is travelling, kept through the turn
	if absf(yaw_rate) > 0.0:
		global_rotate(Vector3.UP, yaw_rate * delta)
	var nfwd := global_basis.z
	nfwd.y = 0.0
	nfwd = nfwd.normalized()
	var nside := Vector3(nfwd.z, 0, -nfwd.x)
	var grip := (HANDBRAKE_GRIP if handbrake else GRIP) * lerpf(0.6, 1.0, h) * Tires.share(Tires.GRIP, flats)
	var slip := moving.dot(nside)
	var new_vs := move_toward(slip, slip * exp(-grip * delta), SLIDE * delta)
	var new_vf := moving.dot(nfwd)
	# What whoever sits in it feels: along from the change of pace, sideways from the turn.
	body.ride((new_vf - flat.dot(fwd)) / delta, new_vf * yaw_rate, new_vf, -lock, delta)
	speed = new_vf
	var v := nfwd * new_vf + nside * new_vs
	velocity.x = v.x
	velocity.z = v.z
	velocity.y = -0.5 if is_on_floor() else velocity.y - _gravity * delta
	var before := velocity
	move_and_slide()
	_knocks(before)
	_after_move(delta)
	_skid_sound(absf(new_vs) + clampf((asked - hold) * 0.12, 0.0, 3.0) + (2.0 if braking and absf(new_vf) > 9.0 and throttle < -0.8 else 0.0))
	var road := Ground.height_at(Vector2(global_position.x, global_position.z)) < -0.05
	if road != _on_road:
		_on_road = road
		body.bump(clampf(absf(new_vf) * 0.07, 0.0, 0.7) * (-1.0 if road else 1.0))
		if not road:
			_up_a_curb()

# ---------------------------------------------------------------- flat tires (tires.gd has the numbers)

## Tire `k` bursts: a bang, a jolt, and the car is a little slower for it. The driver is told once
## in a run what to do about it. False if that one was flat already.
func burst(k: int) -> bool:
	if not body.flatten(k):
		return false
	_burst_t = 0.0
	velocity.x *= 1.0 - Tires.LOST
	velocity.z *= 1.0 - Tires.LOST
	speed *= 1.0 - Tires.LOST
	body.knock(Vector3(0.4 if k % 2 == 0 else -0.4, 0.0, 0.4 if k < 2 else -0.4), 4.0)
	jolted.emit(5.0)
	if occupant != null and occupant.is_in_group("player") and not GameState.flat_told:
		GameState.flat_told = true
		GameState.toast.emit("Flat tire, %s! Brisk Auto Body fits a new one for $%d. Or take another car." % [Tires.NAMES[k], Tires.PRICE])
	return true

func wheels_at() -> Array:
	return body.wheels_at()

## A bullet from the police or a crew hit the car at `point`: now and then it finds a tire, seldom
## the first ones. True if it did.
func shot_by(point: Vector3) -> bool:
	if _shot_t > Tires.POLICE_FORGET:
		_shot_at = 0
	_shot_t = 0.0
	_shot_at += 1
	if body.flats() >= Tires.POLICE_FLATS or Tires.roll() >= Tires.police_chance(_shot_at - 1):
		return false
	_shot_at = 0  # the next tire takes as many bullets again
	return burst(_nearest_tire(point))

## The sound tire nearest to `point`, or 0 with none left.
func _nearest_tire(point: Vector3) -> int:
	var at := to_local(point)
	var best := 0
	var best_d := INF
	for k in 4:
		var d: float = body.hub_at(k).distance_to(at)
		if body.tires[k] == Tires.WHOLE and d < best_d:
			best_d = d
			best = k
	return best

## A knock at `hard` m/s, by one of Tires.CURB, HYDRANT or WALL, that met the car at `point`: only a
## fast one can burst the tire there.
func _knock_a_tire(by: Array, hard: float, point: Vector3) -> void:
	if _burst_t > Tires.REST and body.flats() < 4 and Tires.roll() < Tires.knock_chance(by, hard):
		burst(_nearest_tire(point))

## It came up onto a sidewalk: what counts is how fast it went across the curb.
func _up_a_curb() -> void:
	if Ground.now == null or absf(speed) < Tires.CURB[0]:
		return
	var at := Vector2(global_position.x, global_position.z)
	var to_road := Vector2(Ground.now.to_curb(at + Vector2(0.5, 0)) - Ground.now.to_curb(at - Vector2(0.5, 0)),
			Ground.now.to_curb(at + Vector2(0, 0.5)) - Ground.now.to_curb(at - Vector2(0, 0.5)))
	if to_road.length() < 0.1:
		return
	to_road = to_road.normalized()
	var across := -Vector2(velocity.x, velocity.z).dot(to_road)
	_knock_a_tire(Tires.CURB, across, global_position - Vector3(to_road.x, 0.0, to_road.y) * LENGTH)

## It ran down a hydrant that stood at `at`, at `hard` m/s (world/knocks.gd).
func hit_hydrant(at: Vector3, hard: float) -> void:
	_knock_a_tire(Tires.HYDRANT, hard, at)

## Four sound tires again. Returns how many are new.
func new_tires() -> int:
	return body.new_tires()

## Damage and a small bounce for a wall or car hit this step, by how hard it was hit
## straight on: a scrape along a wall costs nothing. The hit is read from the speed the
## slide took away (move_and_slide removes the part going into whatever it met), which
## holds however many ground contacts the step also reported.
func _knocks(before: Vector3) -> void:
	var lost := Vector3(before.x - velocity.x, 0.0, before.z - velocity.z)
	var into := lost.length()
	if into < 0.05:
		return
	var dmg := crash_damage(into)
	if dmg > 0.0:
		take_damage(dmg)
		knocked(-lost / into, into)
		if is_inside_tree():
			get_tree().call_group("regulars_street", "crash", global_position, into, occupant)
		var told := []
		var wall := Vector3.INF
		for i in get_slide_collision_count():
			var c := get_slide_collision(i)
			var other := c.get_collider()
			if other != null and not other in told and other.has_method("struck"):
				told.append(other)
				other.struck(lost / into, into, c.get_position())
			elif other != null and not other.has_method("struck") and c.get_normal().dot(lost) < -0.5 * into:
				wall = c.get_position()
		if wall != Vector3.INF:
			_knock_a_tire(Tires.WALL, into, wall)
	# Pushed a little off the wall, so the car never sits flush and grinding.
	var away := -lost / into
	var push := minf(into * 0.2, 2.5)
	velocity.x += away.x * push
	velocity.z += away.z * push
	speed = Vector3(velocity.x, 0, velocity.z).dot(Vector3(global_basis.z.x, 0, global_basis.z.z).normalized())

## What a knock of `hard` m/s does to the car but for its health: it rocks, a hard one leaves a
## dent where it met what it hit and breaks glass, and the camera jolts. `way` is where to the
## car was thrown.
func knocked(way: Vector3, hard: float) -> void:
	var local := global_basis.inverse() * Vector3(way.x, 0.0, way.z).normalized()
	body.knock(local, hard)
	jolted.emit(hard)
	_thud(hard)
	if hard < DENTS_FROM:
		return
	CrashFx.play(self, "crunch", clampf(-16.0 + hard, -10.0, 3.0), randf_range(0.85, 1.1))
	var met := Vector3.INF
	for i in get_slide_collision_count():
		var c := get_slide_collision(i)
		if c.get_normal().dot(way) > 0.5:
			met = to_local(c.get_position())
	var at := CarBody.struck_at(local, Vector2(WIDTH * 0.5, LENGTH * 0.47), met)
	body.dent(at, local, hard)
	if hard >= GLASS_FROM and is_inside_tree():
		CrashFx.play(self, "glass", clampf(-14.0 + hard * 0.6, -8.0, 0.0), randf_range(0.9, 1.1))
		CrashFx.splinters(self, global_transform * at + Vector3(0, 0.35, 0), way, hard)

## After moving: the map's edge, a car under the map or inside a building, people in
## the way, the driver, and the distance driven.
func _after_move(delta: float) -> void:
	var xz := Vector2(global_position.x, global_position.z)
	if not edge.is_empty() and Waterfront.is_wet(xz):
		_out_of_water(xz)
		xz = Vector2(global_position.x, global_position.z)
	var kept := inside_edge(xz, edge)
	if kept != xz:
		# The outline stops cars as it stops people: no further out, no speed outwards.
		global_position = Vector3(kept.x, global_position.y, kept.y)
		var out := (xz - kept).normalized()
		var going := maxf(Vector2(velocity.x, velocity.z).dot(out), 0.0)
		velocity -= Vector3(out.x, 0, out.y) * going
		xz = kept
	if global_position.y < -10.0:
		recover()
		xz = Vector2(global_position.x, global_position.z)
	_stuck_check += 1
	if _stuck_check >= 6:
		_stuck_check = 0
		_stuck = _stuck + delta * 6.0 if inside_building() else 0.0
		if _stuck >= STUCK_TIME:
			rescues += 1
			print("CAR_RESCUE from inside a building at (%.0f,%.0f)" % [xz.x, xz.y])
			recover()
			xz = Vector2(global_position.x, global_position.z)
	odometer += minf(xz.distance_to(_last_xz), 5.0)
	_last_xz = xz
	if absf(speed) > 1.0:
		_people(delta)
	if occupant != null and is_instance_valid(occupant):
		occupant.global_transform = global_transform * Transform3D(Basis(), seat())

## True if the car is inside a building (it was pushed or placed into one): a roof over
## it, and walls round it at car height on all four sides, met from outside (building
## colliders are one-sided, so rays from inside see nothing). A street running under a
## raised building or a bridge doesn't count: it is open at car height along the street.
func inside_building() -> bool:
	if not is_inside_tree():
		return false
	var space := get_world_3d().direct_space_state
	var p := global_position
	var skip: Array[RID] = [get_rid()]
	var roof := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, 60.0, p.z), Vector3(p.x, 0.2, p.z), 1, skip))
	if roof.is_empty() or roof.position.y <= 2.5:
		return false
	var mid := p + Vector3(0, 1.0, 0)
	for dir in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK]:
		if space.intersect_ray(PhysicsRayQueryParameters3D.create(mid + dir * 40.0, mid, 1, skip)).is_empty():
			return false
	return true

## Puts the car back on its wheels where it is, facing the way it faced, at rest.
func right_up() -> void:
	var f := global_basis.z
	f.y = 0.0
	if f.length() < 0.01:
		f = -global_basis.y  # nose straight up or down: use the roof's direction
		f.y = 0.0
	var yaw := atan2(f.x, f.z) if f.length() > 0.01 else 0.0
	global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(global_position.x, maxf(global_position.y, 0.0) + 0.3, global_position.z))
	velocity = Vector3.ZERO
	speed = 0.0
	_upside = 0.0

## Stands a car that got into the river on the promenade again, along the shore, at rest and
## no worse for it.
func _out_of_water(at: Vector2) -> void:
	var places = Placement.new(get_world_3d(), null, []) if is_inside_tree() else null
	var dry := Waterfront.dry_spot(at, places, func(p, dir): return _room_for_car(p, dir, PEOPLE_LAYER))
	var along := (dry - Waterfront.nearest_shore(dry)).orthogonal()
	if along.dot(Vector2(global_basis.z.x, global_basis.z.z)) < 0.0:
		along = -along
	global_transform = Transform3D(Basis(Vector3.UP, atan2(along.x, along.y)), Vector3(dry.x, 0.3, dry.y))
	velocity = Vector3.ZERO
	speed = 0.0
	_last_xz = dry

## Moves a car stuck in a building or fallen under the map onto the nearest open
## stretch of street (open sky, room for the car), lined up with the street, at rest.
func recover() -> void:
	var at := Vector2(global_position.x, global_position.z)
	var f := global_basis.z
	f.y = 0.0
	var yaw := atan2(f.x, f.z) if f.length() > 0.01 else 0.0
	var spot := _free_road_spot(at)
	var p: Vector2 = spot[0]
	if spot[1] != Vector2.ZERO:
		var along: Vector2 = spot[1]
		if along.dot(Vector2(f.x, f.z)) < 0.0:
			along = -along
		yaw = atan2(along.x, along.y)
	p = inside_edge(p, edge)
	global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, 0.3, p.y))
	velocity = Vector3.ZERO
	speed = 0.0
	_stuck = 0.0
	_upside = 0.0
	_last_xz = p

## The nearest street point to `at` with open sky over it and room for the car, as
## [point, street direction]; [at, ZERO] with no road grid. Tries each nearby street's
## closest point, then points along it, nearest first.
func _free_road_spot(at: Vector2) -> Array:
	if roads == null:
		return [at, Vector2.ZERO]
	var cands := []
	for r in roads.segs_in(Rect2(at - Vector2(60, 60), Vector2(120, 120))):
		var a: Vector2 = r[0]
		var b: Vector2 = r[1]
		if a.distance_to(b) < 0.5:
			continue
		var dir := (b - a).normalized()
		var q := Geometry2D.get_closest_point_to_segment(at, a, b)
		for k in [0.0, 6.0, -6.0, 12.0, -12.0, 18.0, -18.0, 24.0, -24.0]:
			var c: Vector2 = q + dir * float(k)
			if (c - a).dot(dir) < 0.0 or (c - a).dot(dir) > a.distance_to(b):
				continue
			cands.append([c.distance_to(at), c, dir])
	cands.sort_custom(func(x, y): return x[0] < y[0])
	for c in cands:
		if _room_for_car(c[1], c[2]):
			return [c[1], c[2]]
	return [nearest_road_point(at, roads), Vector2.ZERO]

## True if the car fits at p lined up with `dir`: open sky above (no building, bridge or
## anything else over it) and nothing where its body would be, on layer `also` either.
func _room_for_car(p: Vector2, dir: Vector2, also := 0) -> bool:
	if not is_inside_tree():
		return true
	return Placement.room_for_car(get_world_3d(), p, dir, Vector3(WIDTH + 0.4, HEIGHT - 0.2, LENGTH + 0.6), SOLID | also, [get_rid()])

## People near the car: a walker in its path jumps aside if the car is slow enough to
## see coming; anyone in the footprint at speed is run down (a knockdown: heat and rep
## through their own hurt rules, as for a punch); a slow bump pushes them out of the way,
## stumbling, and they run.
func _people(_delta: float) -> void:
	if not is_inside_tree():
		return
	var spd := absf(speed)
	var travel := global_basis.z * signf(speed)
	travel.y = 0.0
	var inv := global_transform.affine_inverse()
	for n in get_tree().get_nodes_in_group("fightable"):
		if n == occupant or not (n is Node3D) or n.get("health") == null or n.health.is_down():
			continue
		var local: Vector3 = inv * (n as Node3D).global_position
		if absf(local.y) > 2.0:
			continue
		var id: int = n.get_instance_id()
		var lead := spd * _delta if local.z * speed > 0.0 else 0.0  # met by the bumper, not by the windshield
		if absf(local.x) < WIDTH * 0.5 + 0.35 and absf(local.z) < LENGTH * 0.5 + (0.2 + lead if spd >= HIT_SPEED else 0.35):
			if spd < HIT_SPEED:
				_bump(n, local, spd, _delta)
				continue
			if _hit.has(id):
				continue
			_hit[id] = 1.5
			run_down(n, spd)
			continue
		var ahead := local.z * signf(speed)
		if n.has_method("dodge") and ahead > 0.0 and ahead < spd * 0.8 + LENGTH * 0.5 \
				and absf(local.x) < WIDTH * 0.5 + 0.8 and not _hit.has(-id):
			_hit[-id] = 2.0
			n.dodge(global_position, travel, spd)
	if spd > ROLL_OVER:  # nobody on the ground is driven through: they are rolled out from under it
		for n in get_tree().get_nodes_in_group("lying"):
			if n.has_method("roll_aside") and absf(n.global_position.y - global_position.y) < 2.0 \
					and n.global_position.distance_to(global_position) < LENGTH:
				n.roll_aside(self, Vector2(WIDTH, LENGTH) * 0.5)

## Too slow to knock anybody over: whoever is in the way is pushed along by the bumper and out to
## the nearer side.
func _bump(n: Node, local: Vector3, spd: float, delta: float) -> void:
	if spd < 0.3:
		return
	var side := signf(local.x) if absf(local.x) > 0.05 else 1.0
	var way := global_basis.x * side * BUMP_ASIDE
	if local.z * speed > 0.0 and absf(local.z) > LENGTH * 0.5 - 0.8:
		way += global_basis.z * speed
	way.y = 0.0
	if n.has_method("nudged"):
		n.nudged(self, way, delta)
	elif n.has_method("shove"):
		n.shove(way)

## The car hits a person at `spd` m/s: a walker is knocked down, a fighter or cop takes
## melee damage by the speed (a knockdown, never a kill). The driver is the source, so
## heat, rep and a cop's anger follow the usual rules. The car loses a little speed, and they are
## thrown out of its way (thrown.gd), those who can still fight too: those get up again at once.
func run_down(n: Node, spd: float) -> void:
	var way := Vector3(velocity.x, 0.0, velocity.z)
	if way.length() < 1.0:
		way = global_basis.z * (-1.0 if speed < 0.0 else 1.0)
	var hit: Thrown = Thrown.by_car(n, self, way.normalized() * spd, Vector2(WIDTH, LENGTH) * 0.5) if n.has_method("thrown") else null
	var dmg: float
	if n.is_in_group("pedestrians") or n.is_in_group("regulars"):
		dmg = n.health.max_hp
	else:
		dmg = clampf(spd * RAM_DAMAGE, 10.0, 45.0)
	n.health.take(dmg, Damage.MELEE, occupant if occupant != null else _left_by if is_instance_valid(_left_by) else null)
	if hit:
		n.thrown(hit)
	elif not n.health.is_down() and n.has_method("stagger"):
		n.stagger(1.0)
	velocity.x *= 0.85
	velocity.z *= 0.85
	speed *= 0.85
	take_damage(1.0)
	body.knock(global_basis.inverse() * -global_basis.z * signf(speed), spd * 0.35)
	jolted.emit(spd * 0.4)
	_thud(spd * 0.5)

## It knocked something over (world/knocks.gd): `lost` is the share of its speed that took, `hard`
## how it felt in m/s, `hurt` what it did to the car. Only walls and other cars wreck one.
func met_thing(way: Vector3, lost: float, hard: float, hurt: float) -> void:
	velocity.x *= 1.0 - lost
	velocity.z *= 1.0 - lost
	speed *= 1.0 - lost
	take_damage(minf(hurt, health - KEEPS))
	body.knock(global_basis.inverse() * -way, hard)
	if hard > 0.6:
		jolted.emit(hard)
		_thud(hard)

const KEEPS := 8.0  # health a car has left whatever it knocks over

## Empty and far from the player: gone, and the parked car it came from is back.
func _recycle_check(delta: float) -> void:
	if occupant != null or kept:
		_far_t = 0.0
		return
	_far_t += delta
	if _far_t < 1.0:
		return
	_far_t = 0.0
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p == null or p.global_position.distance_to(global_position) <= RECYCLE_DIST or not _curb_free(p):
		return
	recycle()

## Whether the parked car can be back at its curb: nobody there to see it come, and no other car
## left on the spot.
func _curb_free(p: Node3D) -> bool:
	if origin == null or not is_instance_valid(origin) or not origin is Node3D:
		return true
	var at: Vector3 = origin.global_position
	if p.global_position.distance_to(at) < CURB_SEEN:
		return false
	return not get_tree().get_nodes_in_group("drivable").any(func(c): return c != self and c.global_position.distance_to(at) < LENGTH)

func recycle() -> void:
	if origin != null and is_instance_valid(origin) and origin.has_method("release"):
		origin.release()
	recycled.emit()
	queue_free()

# ---------------------------------------------------------------- sounds

static var _thud_stream: AudioStreamWAV
static var _skid_stream: AudioStreamWAV

## A short low knock for a crash, louder the harder it was. Silent in headless runs.
func _thud(hard: float) -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	if _thud_stream == null:
		_thud_stream = _noise_burst(0.35, 90.0, false)
	var p := AudioStreamPlayer3D.new()
	p.stream = _thud_stream
	p.volume_db = clampf(-14.0 + hard, -14.0, 2.0)
	p.unit_size = 8.0
	add_child(p)
	p.play()
	p.finished.connect(p.queue_free)

## Tyre squeal while the car slides sideways.
func _skid_sound(slip: float) -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	var on := slip > 3.5 and is_on_floor()
	if on and _skid == null:
		if _skid_stream == null:
			_skid_stream = _noise_burst(0.6, 1400.0, true)
		_skid = AudioStreamPlayer3D.new()
		_skid.stream = _skid_stream
		_skid.unit_size = 8.0
		add_child(_skid)
	if _skid:
		_skid.volume_db = clampf(-22.0 + slip * 2.0, -22.0, -4.0)
		if on and not _skid.playing:
			_skid.play()
		elif not on and _skid.playing:
			_skid.stop()

## Procedural sound: filtered noise. A thud is low noise falling off fast; a skid is a
## looping squeal (noise through a resonant band near `freq`).
static func _noise_burst(secs: float, freq: float, loop: bool) -> AudioStreamWAV:
	var rate := 22050
	var n := int(secs * rate)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lp := 0.0
	var bp := 0.0
	var k := clampf(TAU * freq / rate, 0.0, 1.0)
	for i in n:
		var t := float(i) / rate
		var x := rng.randf_range(-1.0, 1.0)
		lp += k * (x - lp)
		var v: float
		if loop:
			bp += k * (lp - bp)
			v = (lp - bp) * 2.5 + 0.35 * sin(TAU * freq * 1.5 * t)
			v *= 0.5
		else:
			v = lp * 3.0 * exp(-t * 9.0)
		data.encode_s16(i * 2, int(clampf(v, -1.0, 1.0) * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = rate
	w.stereo = false
	w.data = data
	if loop:
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_end = n
	return w
