extends RefCounted
## A few steps the player takes on their own for a hustle (player.gd, send()): to a place, turned
## toward what they are about to do there. The keys always win: whoever pushes to walk, walks.

const CLOSE := 1.1  # meters: from here on they face their work and go sideways if they must
const THERE := 0.3

var place: Callable  # where to stand, in the world; asked every step, for it may move
var work: Callable  # what to face
var speed := 3.0
var over := false  # let go of, or something else came up
var secs := 0.0

func _init(p: Callable, w: Callable, s: float) -> void:
	place = p
	work = w
	speed = s

func _to(from: Vector3) -> Vector3:
	return ((place.call() as Vector3) - from) * Vector3(1, 0, 1)

## The speed to go at from here, slowing down over the last bit.
func way(from: Vector3) -> Vector2:
	var to := _to(from)
	var far := to.length()
	if far < 0.03:
		return Vector2.ZERO
	return Vector2(to.x, to.z) / far * minf(speed, far * 6.0)

func close(from: Vector3) -> bool:
	return _to(from).length() < CLOSE

func there(from: Vector3) -> bool:
	return _to(from).length() < THERE

## Where to head for from `at` to get to `to` without walking into somebody who stands at `who`:
## round them at `room` meters, to the left (turn 1) or the right (-1) as one goes.
static func past(at: Vector3, to: Vector3, who: Vector3, room: float, turn: float) -> Vector3:
	var d := (who - at) * Vector3(1, 0, 1)
	var way := (to - at) * Vector3(1, 0, 1)
	var near := way * clampf(d.dot(way) / maxf(way.length_squared(), 0.0001), 0.0, 1.0)
	if near.distance_to(d) >= room or near == Vector3.ZERO:
		return to
	var off := asin(minf(room / maxf(d.length(), 0.01), 1.0)) + 0.1
	return at + d.normalized().rotated(Vector3.UP, off * turn) * 1.5

## Which way their work is.
func facing(from: Vector3) -> Vector3:
	return ((work.call() as Vector3) - from) * Vector3(1, 0, 1)
