extends RefCounted
## Getting into a car and out of it, as it is seen: to the door, the door opens, down onto the
## seat with the back first, the legs after, and the door falls shut; out again the other way
## round. Whoever drives sits on the left; from the right they slide across. This only says where
## the person is (car space, pose()) and plays their moves; who they are and what they may do
## meanwhile is up to whoever steps it (player.gd, and pedestrian.gd for a carjacked driver).

const Cars := preload("res://scripts/cars.gd")
const Look := preload("res://scripts/look.gd")

const PACE := 6.4  # m/s round the car to its door: nobody strolls to a car in this game
const WALK_MOST := 0.54  # seconds that takes at most
const TURN := 0.24  # seconds from the handle to the seat, turning round...
const SIT := 0.38  # ...to go down onto its edge...
const LEGS := 0.22  # ...to bring the legs in...
const ACROSS := 0.22  # ...and to slide over from the right
const DOOR_FIRST := 0.1  # the door is moving this long before they are
const RISE := 0.42  # seconds to stand up out of the seat
const AWAY := 0.26  # and to step round the door
const LEAP := 0.24  # out of a car that is going
const EDGE := 0.66  # meters from the car's middle to somebody sitting on the edge of the seat
const HIPS_BACK := -0.27  # meters from the feet to the hips, sitting

var car: Node3D  # drivable_car.gd
var who: Node3D  # the figure
var side := 1.0  # the door: +1 the driver's, on the left (+X)
var out := false
var leap := false
var wait := 0.0  # seconds until they can go for the door
var t := 0.0
var _seat: Vector3
var _door := {}
var _from := Vector3.ZERO
var _from_yaw := 0.0
var _round := Vector3.INF  # the car's corner on the way, if there is one
var _walk := 0.0
var _phase := -1

## Into `car` from `at` (car space), where they face `yaw`.
static func into(d: Node3D, figure: Node3D, at: Vector3, yaw: float):
	var b = new()
	# From the front or the back the driver's door, unless they are well over on the other side:
	# quicker than sliding across.
	b._of(d, figure, 1.0 if at.x >= (-1.1 if absf(at.z) > 2.0 else -0.2) else -1.0)
	b._from = Vector3(at.x, 0.0, at.z)
	b._from_yaw = yaw
	var h: Vector3 = b._handle()
	if absf(at.x) < b._door.out and absf(at.z) > 1.5:
		b._round = Vector3(h.x, 0.0, signf(at.z) * (absf(at.z) + 0.1))
	var far: float = b._from.distance_to(h) if b._round == Vector3.INF else b._from.distance_to(b._round) + b._round.distance_to(h)
	b._walk = clampf(far / PACE, 0.1, WALK_MOST)
	return b

## Out of `car` by the door on `door_side`.
static func out_of(d: Node3D, figure: Node3D, door_side: float, leaping := false):
	var b = new()
	b._of(d, figure, door_side)
	b.out = true
	b.leap = leaping
	if not leaping:
		Art.play(figure, &"sit_drive", 1.0, 0.0)
	return b

func _of(d: Node3D, figure: Node3D, door_side: float) -> void:
	car = d
	who = figure
	side = door_side
	_seat = d.seat()
	_door = d.body.door(side)

## Seconds from now on until they sit at the wheel, or stand beside the car.
func total() -> float:
	if leap:
		return LEAP
	var over := ACROSS if side < 0.0 else 0.0
	return DOOR_FIRST + over + LEGS + RISE + AWAY if out else wait + _walk + TURN + SIT + LEGS + over

func done() -> bool:
	return t >= total()

## Whether whoever sees this may already show them where they stand after it, 0 to 1.
func landed() -> float:
	if not out:
		return 0.0
	var last := LEAP if leap else AWAY
	return smoothstep(0.0, 1.0, clampf((t - (total() - last)) / last, 0.0, 1.0))

func _handle() -> Vector3:
	return Vector3(side * (_door.out + 0.42), 0.0, _door.back + 0.02)

func _beside() -> Vector3:
	return Vector3(side * (_door.out + 0.2), 0.0, _seat.z + HIPS_BACK)

func _edge() -> Vector3:
	return Vector3(side * minf(EDGE, _door.out - 0.2), _up(), _seat.z + HIPS_BACK)

## How high the figure's feet are, sitting.
func _up() -> float:
	return _seat.y + Look.seated(who, _seat.y, Cars.about(car.model)).y

func _pose(at: Vector3, yaw: float) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), at)

func step(delta: float) -> void:
	t += delta
	var full: float = Look.seated(who, _seat.y, Cars.about(car.model)).x
	if out:
		_step_out(full)
	else:
		_step_in(full)

func _enter(phase: int) -> bool:
	if _phase >= phase:
		return false
	_phase = phase
	return true

func _step_in(full: float) -> void:
	var at := t - wait
	if at < 0.0:
		if _enter(0):
			Look.move(who, 0.0)
	elif at < _walk:
		_enter(1)
		Look.move(who, PACE)
		if at > _walk - 0.16:
			car.body.open_door(side, true)
	elif at < _walk + TURN + SIT:
		car.body.open_door(side, true)
		if _enter(2):
			Art.play(who, &"car_enter", 1.0 / (TURN + SIT), 0.14)
	elif not done():
		car.body.open_door(side, at < _walk + TURN + SIT + LEGS)
		if _enter(3):
			Art.play(who, &"sit_drive", 1.0, LEGS)
	who.scale = Vector3.ONE * lerpf(1.0, full, smoothstep(_walk + TURN, _walk + TURN + SIT, at))
	if done():
		car.body.open_door(side, false)
		Look.sit(who, _seat.y, Cars.about(car.model))

func _step_out(full: float) -> void:
	car.body.open_door(side, landed() < 0.5)
	if leap:
		who.scale = Vector3.ONE * lerpf(full, 1.0, landed())
		return
	var over := DOOR_FIRST + (ACROSS if side < 0.0 else 0.0)
	if t > over and _enter(1):
		Art.play(who, &"car_exit", 0.02, LEGS)  # its first moment: sitting, the feet on the ground
	if t > over + LEGS and _enter(2):
		Art.play(who, &"car_exit", 1.0 / RISE, 0.0)
	if t > over + LEGS + RISE and _enter(3):
		Look.move(who, 1.6)
	who.scale = Vector3.ONE * lerpf(full, 1.0, smoothstep(over + LEGS, over + LEGS + RISE, t))
	if done():
		Look.stand(who)

## Where they are now, in the space of the car's body.
func pose() -> Transform3D:
	var seat := Vector3(_seat.x, _up(), _seat.z)
	var near := Vector3(side * _seat.x, seat.y, _seat.z)
	if leap:
		return _pose(seat.lerp(_beside() + Vector3(0, 0.25, 0), landed()), 0.0)
	return _out_pose(seat, near) if out else _in_pose(seat, near)

func _in_pose(seat: Vector3, near: Vector3) -> Transform3D:
	var at := t - wait
	var h := _handle()
	var to_handle := -side * 1.0  # turned toward the door
	if at < _walk:
		var k := clampf(at / _walk, 0.0, 1.0)
		var p := _from.lerp(h, smoothstep(0.0, 1.0, k))
		var way := h - _from
		if _round != Vector3.INF:
			var first := _from.distance_to(_round) / (_from.distance_to(_round) + _round.distance_to(h))
			p = _from.lerp(_round, k / first) if k < first else _round.lerp(h, (k - first) / (1.0 - first))
			way = _round - _from if k < first else h - _round
		var yaw := to_handle
		if way.length() > 0.6 and k < 0.8:
			yaw = atan2(way.x, way.z)
		_from_yaw = lerp_angle(_from_yaw, yaw, 0.25) if k > 0.0 else _from_yaw
		return _pose(p, _from_yaw)
	at -= _walk
	if at < TURN:
		var k := smoothstep(0.0, 1.0, at / TURN)
		return _pose(h.lerp(_beside(), k), lerpf(to_handle, side * PI * 0.5, k))
	at -= TURN
	if at < SIT:
		var k := smoothstep(0.0, 1.0, at / SIT)
		return _pose(_beside().lerp(_edge(), k), side * PI * 0.5)
	at -= SIT
	if at < LEGS:
		var k := smoothstep(0.0, 1.0, at / LEGS)
		return _pose(_edge().lerp(near, k), side * PI * 0.5 * (1.0 - k))
	at -= LEGS
	return _pose(near.lerp(seat, smoothstep(0.0, ACROSS, at)), 0.0)

func _out_pose(seat: Vector3, near: Vector3) -> Transform3D:
	var at := t - DOOR_FIRST
	if side < 0.0:
		if at < ACROSS:
			return _pose(seat.lerp(near, smoothstep(0.0, ACROSS, at)), 0.0)
		at -= ACROSS
	if at < LEGS:
		var k := smoothstep(0.0, 1.0, maxf(at, 0.0) / LEGS)
		return _pose(near.lerp(_edge(), k), side * PI * 0.5 * k)
	at -= LEGS
	var up := smoothstep(0.0, 1.0, clampf(at / RISE, 0.0, 1.0))
	return _pose(_edge().lerp(_beside(), up), side * PI * 0.5)
