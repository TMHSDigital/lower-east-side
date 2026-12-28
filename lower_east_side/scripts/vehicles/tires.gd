extends RefCounted
## Flat tires (#125): every number about them, and the rules as plain functions. What bursts one, how
## it changes the driving, how it looks and sounds, what traffic and the police do with one, and what
## a new one costs. The look and the sound are car_body.gd's, which keeps the state of each wheel.
##
## Wheels are numbered 0 front left (+X), 1 front right, 2 rear left, 3 rear right.


enum { WHOLE, FLAT, RIM }

const NAMES: Array[String] = ["front left", "front right", "rear left", "rear right"]

# ---- the police shooting at your car (only in a Manhunt, when they shoot at all)
const POLICE_FIRST := 0.04  # chance that a police bullet that hits your car hits a tire: the first ones...
const POLICE_SURE := 2  # ...this many, then...
const POLICE_STEP := 0.12  # ...so much more with every further one...
const POLICE_MOST := 0.45  # ...up to this
const POLICE_FORGET := 20.0  # seconds without a hit after which it starts over
const POLICE_FLATS := 2  # flats after which their bullets find no more tires

# ---- your own shots: a tire is hit by aiming at it
const UNDER := 1.6  # from ahead or behind, a tire is hit up to this share of its radius above the road
const AIM_SLACK := 0.05  # meters past the edge of a tire that still count

# ---- the curb, a hydrant, a wall: [m/s from which one can burst, the chance there, m/s at which it is most, that chance]
const CURB := [16.0, 0.15, 26.0, 0.6]  # up it, and across, not along: 36 mph and 58 mph
const HYDRANT := [14.0, 0.25, 25.0, 0.8]  # 31 mph and 56 mph
const WALL := [13.0, 0.2, 24.0, 0.7]  # straight into it: 29 mph and 54 mph
const REST := 2.0  # seconds after one bursts until a knock can burst another

# ---- driving on one: with one flat, two, three or four
const TOP: Array[float] = [1.0, 0.65, 0.42, 0.32, 0.28]  # share of the top speed
const PULL: Array[float] = [1.0, 0.8, 0.55, 0.45, 0.4]  # ...of the engine's pull...
const LEAST_PULL := 0.35  # ...but enough to get away, whatever else is wrong with the car
const BRAKES: Array[float] = [1.0, 0.7, 0.45, 0.35, 0.3]
const HOLD: Array[float] = [1.0, 0.72, 0.48, 0.4, 0.35]  # ...of how fast it can take a corner...
const GRIP: Array[float] = [1.0, 0.5, 0.3, 0.25, 0.22]  # ...and of how soon a slide is over
const DRAG := 0.2  # m/s² more rolling resistance for each...
const TOO_FAST := 4.0  # ...and so much while it still goes faster than it can now
const SIDE_FRONT := 0.24  # share of the wheel's lock by which a flat front tire pulls to its side...
const SIDE_REAR := 0.11  # ...and a rear one
const SIDE_ONE := 0.5  # with only one flat, it pulls this much of that: short taps on a key hold it
const SIDE_FROM := 3.0  # m/s from which it pulls in full
const LOST := 0.06  # share of the speed the burst takes

# ---- how it looks
const WOBBLE := 0.33  # radians a flat tire sits askew on its axle (19 degrees: as the wheels once did)
const LEAN := 0.1  # radians it leans over, besides
const SINK := 0.06  # meters the axle sinks there on a flat tire; on the rim, by all the rubber
const SINK_RATE := 0.12  # meters a second: the air goes out in half a second
const WIDER := 1.14  # how much the rubber spreads
const RIM_WOBBLE := 0.35  # share of the wobble that is left on the rim
const RIM_AFTER := 260.0  # meters driven until the rubber is gone and it runs on the rim
const RIM_FROM := 0.74  # share of the tire's radius up to which it is rim

# ---- how it sounds
const FLAP_FROM := 1.0  # m/s from which it flaps, once a turn of the wheel
const HEARD := 55.0  # meters
const SPARKS_FROM := 3.0  # m/s from which the bare rim throws sparks

# ---- the others
const LIMP := 5.0  # m/s traffic rolls on with one, looking for a place at the curb...
const LIMP_FOR := 3.0  # ...for so many seconds at least...
const LIMP_MOST := 12.0  # ...and so many at most
const CORNER := 12.0  # meters from a corner nobody stops on purpose
const ASIDE := 1.5  # meters to the right of its lane it pulls over, as far as there is room
const STANDS := 25.0  # seconds it stands with its hazard lights on, until it is taken off the street, unseen...
const FIXED := 50.0  # ...or, watched all the while, has changed the tire and drives on
const POLICE_BACK := 45.0  # seconds until another patrol car may take the place of one with a flat

# ---- repair
const PRICE := 40  # dollars a tire, at Brisk Auto Body
const REPAIR_REACH := 7.5  # meters from its door
const REPAIR_SPEED := 1.5  # m/s: the car has to stand

## Chance that the police bullet that hits your car now hits a tire, `before` having hit it already.
static func police_chance(before: int) -> float:
	return minf(POLICE_FIRST + POLICE_STEP * maxi(before - POLICE_SURE + 1, 0), POLICE_MOST)

## Chance that a knock at `speed` m/s bursts a tire, by one of CURB, HYDRANT or WALL.
static func knock_chance(by: Array, speed: float) -> float:
	if speed < by[0]:
		return 0.0
	return lerpf(by[1], by[3], clampf((speed - by[0]) / (by[2] - by[0]), 0.0, 1.0))

static func share(of: Array[float], flats: int) -> float:
	return of[clampi(flats, 0, of.size() - 1)]

## Which way the flat ones pull, as a share of the wheel's lock: below 0 to the left.
static func pulls(state: Array) -> float:
	var out := 0.0
	var share := SIDE_ONE if state.count(WHOLE) == state.size() - 1 else 1.0
	for k in state.size():
		if state[k] != WHOLE:
			out += share * (SIDE_FRONT if k < 2 else SIDE_REAR) * (-1.0 if k % 2 == 0 else 1.0)
	return out

static func price(flats: int) -> int:
	return PRICE * flats

## The first tire a shot from `from` to `to` meets, of any car on the street or at the curb:
## {car, wheel, point}, or {} if it meets none. `to` is where it met something solid (the box of a
## car, a wall, the ground) and `met` what: beyond that, only the wheels in that car's own box count.
static func in_line(tree: SceneTree, from: Vector3, to: Vector3, met: Object = null) -> Dictionary:
	var best := {}
	var best_d := INF
	var way := (to - from).normalized()
	for group in ["drivable", "traffic", "parked_bodies"]:
		for car in tree.get_nodes_in_group(group):
			if not car is Node3D or not car.has_method("wheels_at"):
				continue
			var near := Geometry3D.get_closest_point_to_segment(car.global_position, from, to)
			if near.distance_squared_to(car.global_position) > 16.0:
				continue
			var at: Array = car.wheels_at()  # [where the car is seen, its wheels in cars.gd]
			if at.is_empty():
				continue
			var k := _hit(at[0], at[1], from, to + way * (1.2 if car == met else 0.0))
			if k.is_empty():
				continue
			var d: float = from.distance_to(k.point)
			if d < best_d and _open(at[0], at[1], from, k.point):
				best_d = d
				best = {"car": car, "wheel": k.wheel, "point": k.point}
	return best

## Which wheel of a car standing at `frame` the line meets first: {wheel, point}.
static func _hit(frame: Transform3D, w: Array, from: Vector3, to: Vector3) -> Dictionary:
	var inv := frame.affine_inverse()
	var a := inv * from
	var b := inv * to
	var out := {}
	var best := INF
	for k in 4:
		var hub := Vector3(w[0] if k % 2 == 0 else -w[0], w[1], w[2] if k < 2 else w[3])
		var half := Vector3(w[4], w[1], w[1]) + Vector3(0.03, AIM_SLACK, AIM_SLACK)
		var p = AABB(hub - half, half * 2.0).intersects_segment(a, b)
		if p == null or a.distance_to(p) >= best:
			continue
		var off: Vector3 = p - hub
		if Vector2(off.y, off.z).length() > w[1] + AIM_SLACK and absf(off.x) >= half.x - 0.001:
			continue  # past the round of it, at a corner of its box
		best = a.distance_to(p)
		out = {"wheel": k, "point": frame * p}
	return out

## Whether the car's body leaves the tire open to a shot from there: from the side it does, and from
## ahead or behind below the bumper.
static func _open(frame: Transform3D, w: Array, from: Vector3, point: Vector3) -> bool:
	var inv := frame.affine_inverse()
	var a := inv * from
	var p := inv * point
	var way := (p - a).normalized()
	if absf(way.x) > 0.3 and signf(p.x) == -signf(way.x) and absf(p.x) > w[0] + w[4] * 0.5:
		return true
	return p.y < w[1] * UNDER and signf(p.z) == -signf(way.z)

static var luck := -1.0  # from 0 on, what roll() always gives, for the tests: at 0 whatever can burst does

static func roll() -> float:
	return randf() if luck < 0.0 else luck
