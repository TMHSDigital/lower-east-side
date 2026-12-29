extends Camera3D
## The chase camera while driving: behind and above the car, further back and wider the
## faster it goes, swinging round after the car's heading with a little lag so turns
## and drifts read. The mouse or right stick looks around; let go and, once the car is
## moving, the view eases back behind it. A wall between the car and the camera pulls
## the camera in front of it; other cars don't, they go faint instead (see_past_cars.gd). Placed
## every frame at the car's drawn position (between physics steps), so it is smooth at any frame rate.

const SeePastCars := preload("res://scripts/see_past_cars.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")
const NEAR_DIST := 6.2  # metres behind the car at a standstill...
const FAR_DIST := 8.8  # ...and at top speed
const NEAR_HEIGHT := 2.3
const FAR_HEIGHT := 2.8
const SLOW_FOV := 70.0
const FAST_FOV := 84.0
const FOLLOW := 4.0  # how fast the view swings round after the car's heading, per second
const LOOK_RETURN := 1.5  # seconds after the last look before the view eases back
const SHAKE := Vector3(0.022, 0.016, 0.035)  # radians at the worst: nod, turn, tip
const SHAKE_FADE := 2.2  # per second
const VIEW_IN := Vector2(0.45, 1.0)  # seconds the view takes to behind the car: from near there, and from its front...
const ROUND_AT := 3.6  # ...and how far it stays from its middle on the way
const RADIUS := 0.3  # the camera keeps this far off walls
const PACE_EASE := 3.5  # per second: a crash stops the car at once, but not how far back the view is
const BACK_OUT := 3.0  # per second: in front of a wall at once, but back out again gently

var car: Node3D  # drivable_car.gd
var _yaw := 0.0  # the heading the view follows, lagging the car's
var _look := 0.0  # extra yaw from looking around
var _tilt := 0.0  # extra pitch from looking around
var _idle := 99.0  # seconds since the last look
var _snapped := false
var _pace := 0.0  # the car's speed as the framing goes by it
var _room := 1.0  # the share of the way back that a wall leaves, as it eases out
var _shake := 0.0  # a knock, 1 for the worst, dying away
var _from := Transform3D()  # where the view was before the player got in...
var _blend := 0.0  # ...how much of it is left...
var _in := 1.0  # ...how long that takes...
var _stay := 0.0  # ...and the seconds before it starts: until they sit, it only turns to the car...
var _stays := 0.0  # ...out of these

## Distance behind, height and field of view for a speed (m/s) out of `top`.
static func framing(speed: float, top: float) -> Vector3:
	var t := clampf(absf(speed) / maxf(top, 0.01), 0.0, 1.0)
	return Vector3(lerpf(NEAR_DIST, FAR_DIST, t), lerpf(NEAR_HEIGHT, FAR_HEIGHT, t), lerpf(SLOW_FOV, FAST_FOV, t))

func _ready() -> void:
	top_level = true
	far = 1500.0
	fov = SLOW_FOV

## Starts following a car, straight behind it; or from where the view was, after `stay` seconds.
func follow(c: Node3D, from := Transform3D(), stay := 0.0) -> void:
	if car != null and is_instance_valid(car) and car.jolted.is_connected(jolt):
		car.jolted.disconnect(jolt)
	car = c
	car.jolted.connect(jolt)
	_shake = 0.0
	_from = from
	_blend = 0.0 if from == Transform3D() else 1.0
	_stay = stay if _blend > 0.0 else 0.0
	_stays = _stay
	_snapped = false
	_room = 1.0
	_look = 0.0
	_tilt = 0.0
	_idle = 99.0

## A knock of `hard` m/s shakes the view.
func jolt(hard: float) -> void:
	_shake = clampf(maxf(_shake, 0.25 + hard * 0.05), 0.0, 1.0)

## Looks around by a mouse or stick movement (radians of yaw and pitch).
func look(dyaw: float, dpitch: float) -> void:
	_look = wrapf(_look + dyaw, -PI, PI)
	_tilt = clampf(_tilt + dpitch, -0.5, 0.6)
	_idle = 0.0

## Someone is getting in: the view stays where it was and turns to the car.
func _watch(mid: Vector3, delta: float) -> void:
	_stay -= delta
	var k := smoothstep(0.0, 1.0, 1.0 - maxf(_stay, 0.0) / _stays)
	var far := _from.origin.distance_to(mid)
	var aim := (_from.origin - _from.basis.z * far).lerp(mid, k)
	var seen := Transform3D(_from.basis, _from.origin)
	if aim.distance_to(seen.origin) > 0.1:
		seen = seen.looking_at(aim, Vector3.UP)
	if _stay <= 0.0:
		_from = seen
		_blend = 1.0
		var a := _from.origin - mid
		var b := global_position - mid
		_in = lerpf(VIEW_IN.x, VIEW_IN.y, absf(angle_difference(atan2(a.x, a.z), atan2(b.x, b.z))) / PI)
		_from.origin -= mid  # from here on it goes along with the car
	global_transform = seen

## From where the view was round the car to where it goes, `k` of the way, never
## over its roof or through it.
func _come_round(mid: Vector3, k: float, space: PhysicsDirectSpaceState3D, skip: Array[RID]) -> void:
	var a := _from.origin
	var b := global_position - mid
	var flat_a := Vector2(a.x, a.z)
	var flat_b := Vector2(b.x, b.z)
	var yaw := lerp_angle(flat_a.angle(), flat_b.angle(), k)
	var far := lerpf(flat_a.length(), flat_b.length(), k)
	far = maxf(far, lerpf(flat_a.length(), ROUND_AT, minf(k * 4.0, 1.0)))
	var at := mid + Vector3(cos(yaw) * far, lerpf(a.y, b.y, k), sin(yaw) * far)
	var hit := SeePastCars.wall_between(space, mid, at, 1 | Waterfront.OVERHEAD, skip)
	if not hit.is_empty() and k > 0.0:
		at = (hit.position + (mid - at).normalized() * RADIUS).lerp(at, smoothstep(0.8, 1.0, k))
	var aim := (mid + a - _from.basis.z * a.length()).lerp(global_position - global_basis.z * b.length(), k)
	global_position = at
	if aim.distance_to(at) > 0.1:
		look_at(aim, Vector3.UP)

func _process(delta: float) -> void:
	if car == null or not is_instance_valid(car) or not current:
		return
	var xf: Transform3D = car.drawn_transform()
	var fwd := xf.basis.z
	fwd.y = 0.0
	var heading := atan2(fwd.x, fwd.z) if fwd.length() > 0.01 else _yaw
	if not _snapped:
		_yaw = heading
		_pace = absf(car.speed)
		_snapped = true
	_yaw = lerp_angle(_yaw, heading, 1.0 - exp(-FOLLOW * delta))
	_idle += delta
	var spd: float = car.speed
	if _idle > LOOK_RETURN and absf(spd) > 2.0:
		_look = lerp_angle(_look, 0.0, 1.0 - exp(-2.5 * delta))
		_tilt = lerpf(_tilt, 0.0, 1.0 - exp(-2.5 * delta))
	_pace = lerpf(_pace, absf(spd), 1.0 - exp(-PACE_EASE * delta))
	var f := framing(_pace, car.MAX_SPEED)
	var yaw := _yaw + _look
	var back := Vector3(sin(yaw), 0, cos(yaw))
	var pivot := xf.origin + Vector3(0, 1.4, 0)
	var want := pivot - back * f.x * cos(_tilt) + Vector3(0, f.y - 1.4 + f.x * sin(_tilt), 0)
	var space := car.get_world_3d().direct_space_state
	var skip: Array[RID] = [car.get_rid()]
	var hit := SeePastCars.wall_between(space, pivot, want, 1 | Waterfront.OVERHEAD, skip)
	var room := 1.0 if hit.is_empty() else maxf(pivot.distance_to(hit.position) - RADIUS, 0.05) / pivot.distance_to(want)
	_room = room if room < _room else lerpf(_room, room, 1.0 - exp(-BACK_OUT * delta))
	want = pivot.lerp(want, _room)
	global_position = want
	var aim := xf.origin + Vector3(0, 1.1, 0) + back * 3.0
	if aim.distance_to(want) > 0.1:
		look_at(aim, Vector3.UP)
	fov = lerpf(fov, framing(spd, car.MAX_SPEED).z, 1.0 - exp(-3.0 * delta))
	if _stay > 0.0:
		_watch(xf.origin + Vector3(0, 1.1, 0), delta)
	elif _blend > 0.0:
		_blend = maxf(0.0, _blend - delta / _in)
		_come_round(xf.origin + Vector3(0, 1.1, 0), smoothstep(0.0, 1.0, 1.0 - _blend), space, skip)
	if _shake > 0.0:
		_shake = move_toward(_shake, 0.0, SHAKE_FADE * delta)
		var at := Time.get_ticks_msec() * 0.001
		var much := _shake * _shake
		global_basis *= Basis.from_euler(Vector3(sin(at * 79.0) * SHAKE.x, sin(at * 67.0 + 1.0) * SHAKE.y, sin(at * 53.0 + 2.0) * SHAKE.z) * much)
