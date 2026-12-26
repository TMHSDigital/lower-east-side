extends RefCounted
## Someone a car has hit, from the bumper to where they come to lie. The car's speed carries them
## ahead of it and to the side, out of its lane; they fly a little, land, slide and stop. Walls,
## parked cars and fences stop them, with room for the whole body to lie, and the car that hit
## them, still rolling, pushes them on rather than driving through them. Whoever is thrown keeps one
## of these, calls step() every tick, and goes where it says (pedestrian.gd, regular.gd, npc/fighter.gd).

const Waterfront := preload("res://scripts/world/waterfront.gd")

const AHEAD := 1.5  # m/s they go faster than the car, at first
const ASIDE := 2.6  # m/s out of its lane...
const ASIDE_MORE := 0.09  # ...and more for every m/s of the car
const GLANCE := 0.45  # share of the car's speed someone takes along who only met its flank
const CARRY := 0.3  # seconds before the air and the street begin to slow them
const AIR := 9.0  # m/s lost a second in the air...
const SLIDE := 15.0  # ...and along the ground
const FALL := 14.0  # m/s^2
const UP := 1.1  # m/s upward from the slowest car that knocks anybody over...
const UP_MORE := 0.11  # ...and more for every m/s
const MOST_UP := 3.6
const THICK := 0.3  # half of a body
const HARD := 1 | 4 | 32 | Waterfront.LOW_WALL  # walls and cars, parked cars, fences and boxes along the curb
## How far a body on the ground reaches toward where its face was turned, and the other way.
const ON_BACK := Vector2(0.75, 1.05)
const ON_FACE := Vector2(1.5, 0.3)

var vel := Vector3.ZERO  # along the ground
var up := 0.0
var height := 0.0  # above the ground
var yaw := 0.0  # which way they are turned, once down
var face_down := false  # hit from behind: they fall forward
var _car: Node3D
var _side := 0.0  # 1 out to the left of the car (its +X), -1 to the right
var _t := 0.0
var _pushed := false  # out of the way of the car, in the last tick
var _half := Vector2.ZERO  # the car's half width and length

static var _ball: SphereShape3D

## `who` stands where the car `car`, going `way` (m/s, along the ground), has just hit them.
static func by_car(who: Node3D, car: Node3D, way: Vector3, half: Vector2):
	var t = new()
	t._car = car
	t._half = half
	var spd := way.length()
	var fwd := way / maxf(spd, 0.01)
	var left := Vector3(fwd.z, 0.0, -fwd.x)
	if left.dot(car.global_basis.x) < 0.0:
		left = -left  # it goes backward
	var off := (who.global_position - car.global_position) * Vector3(1, 0, 1)
	var over := off.dot(left)
	t._side = signf(over)
	if absf(over) < 0.25:  # dead ahead: to the side with more room
		t._side = 1.0 if t._room(who, left) >= t._room(who, -left) else -1.0
	var glancing := off.dot(fwd) < half.y - 0.4 and absf(over) > half.x - 0.2
	t.vel = fwd * (spd * GLANCE if glancing else spd + AHEAD) + left * t._side * (ASIDE + spd * ASIDE_MORE)
	t.up = minf(UP + spd * UP_MORE, MOST_UP) * (0.6 if glancing else 1.0)
	t._fall_from(who, -t.vel if glancing else -fwd)
	return t

## A body that lies in the way of a car that rolls on is pushed aside.
static func roll_aside(who: Node3D, car: Node3D, half: Vector2, on_face: bool):
	var t = new()
	t._car = car
	t._half = half
	var right: Vector3 = car.global_basis.x
	t._side = 1.0
	if (who.global_position - car.global_position).dot(right) < 0.0:
		t._side = -1.0
	t.yaw = who.global_rotation.y
	t.face_down = on_face
	t._t = CARRY
	return t

## They fall away from the blow, which came from the way `from`: onto the back if they saw it
## coming, forward if it came from behind.
func _fall_from(who: Node3D, from: Vector3) -> void:
	face_down = from_behind(who, from)
	var straight := atan2(from.x, from.z) + (PI if face_down else 0.0)
	yaw = straight
	if not who.is_inside_tree():
		return
	for turn in [0.0, 0.4, -0.4, 0.8, -0.8, 1.2, -1.2, 1.57, -1.57]:  # with a wall right behind them, along it
		yaw = straight + turn
		if _hits(who, who.global_position).is_empty():
			return
	yaw = straight

## Whether a blow that came from the way `from` hits `who` in the back.
static func from_behind(who: Node3D, from: Vector3) -> bool:
	return who.global_basis.z.dot(from) < 0.0

## The two ends of the body on the ground.
func ends(at: Vector3) -> Array[Vector3]:
	var f := Vector3(sin(yaw), 0.0, cos(yaw))
	var r := ON_FACE if face_down else ON_BACK
	return [at + f * r.x, at - f * r.y]

func moving() -> bool:
	return height > 0.0 or up > 0.0 or vel.length() > 0.05 or _t < CARRY or _pushed

## A tick: returns where `who` is after it, on the ground; `height` is how far above it they are.
func step(who: Node3D, delta: float) -> Vector3:
	_t += delta
	var at := who.global_position
	up -= FALL * delta
	height += up * delta
	if height <= 0.0:
		height = 0.0
		up = 0.0
	if _t > CARRY:
		vel = vel.move_toward(Vector3.ZERO, (AIR if height > 0.0 else SLIDE) * delta)
	var out := _out_of_the_way(at, delta)
	_pushed = out != Vector3.ZERO
	var by := vel * delta + out
	if who.is_inside_tree() and by.length() > 0.0001:
		by = _as_far_as(who, at, by)
	return at + by

## Out from under the car that hit them, for as long as it rolls on over the spot.
func _out_of_the_way(at: Vector3, delta: float) -> Vector3:
	if not is_instance_valid(_car) or not _car.is_inside_tree():
		return Vector3.ZERO
	var left: Vector3 = _car.global_basis.x * Vector3(1, 0, 1)
	var way := _side
	if absf(vel.dot(left)) > 0.5:
		way = signf(vel.dot(left))
	var fwd: Vector3 = _car.global_basis.z * Vector3(1, 0, 1)
	var deep := 0.0
	var reach := ends(at)
	for i in 5:
		var off: Vector3 = reach[0].lerp(reach[1], i / 4.0) - _car.global_position
		if absf(off.dot(fwd)) < _half.y + THICK:
			deep = maxf(deep, _half.x + THICK - off.dot(left) * way)
	if deep <= 0.0:
		return Vector3.ZERO
	return left.normalized() * way * minf(deep, 7.0 * delta)

## `by`, or as much of it as leaves the body clear of what is hard; along a wall rather than into it.
func _as_far_as(who: Node3D, at: Vector3, by: Vector3) -> Vector3:
	for i in 2:
		var hit := _touch(who, at, by)
		if hit == Vector3.ZERO:
			return by
		vel = vel.slide(hit) if vel.dot(hit) < 0.0 else vel
		by = by.slide(hit)
	return by if _touch(who, at, by) == Vector3.ZERO else Vector3.ZERO

## The way out of what a body on its way `by` would touch, or zero for nothing.
func _touch(who: Node3D, at: Vector3, by: Vector3) -> Vector3:
	for n: Vector3 in _hits(who, at + by):
		if n.dot(by) < 0.0:
			return n
	return Vector3.ZERO

## The ways out of all that is hard where a body lies at `at`.
func _hits(who: Node3D, at: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var space := who.get_world_3d().direct_space_state
	var but: Array[RID] = []
	if is_instance_valid(_car) and _car is CollisionObject3D:
		but.append((_car as CollisionObject3D).get_rid())
	if who is CollisionObject3D:
		but.append((who as CollisionObject3D).get_rid())
	if _ball == null:
		_ball = SphereShape3D.new()
		_ball.radius = THICK
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _ball
	q.collision_mask = HARD
	q.exclude = but
	var reach := ends(at)
	for i in 4:
		var p := reach[0].lerp(reach[1], i / 3.0) + Vector3(0, 0.55, 0)
		q.transform = Transform3D(Basis(), p)
		var hit := space.get_rest_info(q)
		if not hit.is_empty():
			var n: Vector3 = hit.normal * Vector3(1, 0, 1)
			if n.length() < 0.1:
				n = (p - hit.point) * Vector3(1, 0, 1)
			out.append(n.normalized())
	return out

## How far it is from `who` to the next hard thing that way, up to 6 m.
func _room(who: Node3D, way: Vector3) -> float:
	if not who.is_inside_tree():
		return 6.0
	var from := who.global_position + Vector3(0, 0.8, 0)
	var but: Array[RID] = []
	if _car is CollisionObject3D:
		but.append((_car as CollisionObject3D).get_rid())
	if who is CollisionObject3D:
		but.append((who as CollisionObject3D).get_rid())
	var hit := who.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + way * 6.0, HARD, but))
	return 6.0 if hit.is_empty() else from.distance_to(hit.position)
