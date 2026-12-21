extends RefCounted
## A police chase while you drive: cop_director.gd keeps one of these. While you're in
## a car at Wanted or worse and haven't lost them, you're pursued: the patrol cars
## come after the car and heat doesn't cool. Stay out of every patrol car's and cop's
## sight (no clear line within SIGHT_RANGE) for the level's LOSE_AFTER seconds and
## you've lost them: heat cools as usual, the extra cars leave, and only a cop or
## patrol car running into you again (within SPOT_RANGE, in plain sight) starts it
## over. Sit still with a patrol car up against you for BOX_TIME and you're boxed in:
## pulled out of the car and busted.
##
## The rules are plain functions; step() runs them on the state, so tests can drive
## it frame by frame without a city.

## Seconds out of sight to lose them, by heat level (Calm, Noticed, Wanted, Hunted, Manhunt).
const LOSE_AFTER := [0.0, 0.0, 12.0, 20.0, 30.0]
## Patrol cars on the streets, by heat level: the one car until Hunted, then 2, then 3.
const CARS_PER_LEVEL := [1, 1, 1, 2, 3]
const SIGHT_RANGE := 60.0  # metres: further than this a patrol car or cop has lost sight of you
const SPOT_RANGE := 30.0  # once lost, this close in plain sight and they're on you again
const BOX_SPEED := 1.0  # m/s: slower than this the car counts as stopped
const BOX_GAP := 4.0  # metres between a patrol car's body and yours
const BOX_TIME := 3.0  # seconds stopped with a patrol car that close: busted
const EXTRA_AWAY := 120.0  # an extra patrol car joins at least this far from the player
const HALF := Vector2(0.95, 2.2)  # a car's half width and half length

# ---------------------------------------------------------------- plain functions

## Whether `seconds_out_of_sight` is long enough to have lost the police at `level`:
## 12 s Wanted, 20 s Hunted, 30 s in a Manhunt. Below Wanted nobody is chasing, so yes.
static func lost_them(seconds_out_of_sight: float, level: int) -> bool:
	if level < 2:
		return true
	return seconds_out_of_sight >= LOSE_AFTER[clampi(level, 0, LOSE_AFTER.size() - 1)]

## How many patrol cars the director keeps out at a heat level.
static func cars_wanted(level: int) -> int:
	return CARS_PER_LEVEL[clampi(level, 0, CARS_PER_LEVEL.size() - 1)]

## Whether a car going `speed` m/s with the nearest patrol car `gap` metres off is held
## in: stopped (either way) with the patrol car right up against it.
static func boxed(speed: float, gap: float) -> bool:
	return absf(speed) < BOX_SPEED and gap <= BOX_GAP

## The gap in metres between two cars' footprints (each HALF wide and long about its
## transform's origin, on the ground plane), 0 if they touch or overlap. Sampled at
## each car's corners and edge midpoints against the other's box: close enough for
## "is a patrol car up against me", and cheap.
static func footprint_gap(a: Transform3D, b: Transform3D) -> float:
	return minf(_points_to_box(a, b), _points_to_box(b, a))

static func _points_to_box(box: Transform3D, other: Transform3D) -> float:
	var inv := box.affine_inverse()
	var best := INF
	for x in [-1.0, 0.0, 1.0]:
		for z in [-1.0, 0.0, 1.0]:
			var p: Vector3 = inv * (other * Vector3(x * HALF.x, 0.0, z * HALF.y))
			var d := Vector2(maxf(absf(p.x) - HALF.x, 0.0), maxf(absf(p.z) - HALF.y, 0.0)).length()
			best = minf(best, d)
	return best

# ---------------------------------------------------------------- state

var out_of_sight := 0.0  # seconds no patrol car or cop has had you in sight
var lost := false  # they've lost you; true until one runs into you again
var box_t := 0.0  # seconds boxed in
var chasing := false  # you're in a car, Wanted or worse, and they haven't lost you

## One step of the chase. `level` the heat level, `in_car` whether the player drives,
## `seen` any patrol car or cop has a clear line within SIGHT_RANGE, `seen_near` within
## SPOT_RANGE, `speed` the player's car's speed, `gap` the nearest patrol car's
## footprint_gap (INF for none). Returns &"lost" the step they lose you, &"boxed" the
## step a box-in completes (the caller busts), &"found" when a lost chase starts again,
## else &"".
func step(delta: float, level: int, in_car: bool, seen: bool, seen_near: bool, speed: float, gap: float) -> StringName:
	if level < 2:
		reset()
		return &""
	var ev := &""
	if lost:
		if not seen_near:
			chasing = false
			box_t = 0.0
			return &""
		lost = false
		out_of_sight = 0.0
		ev = &"found"
	if not in_car:
		# On foot the cops on foot do the chasing (cop.gd); nothing to lose or box in.
		chasing = false
		out_of_sight = 0.0
		box_t = 0.0
		return ev
	chasing = true
	out_of_sight = 0.0 if seen else out_of_sight + delta
	if lost_them(out_of_sight, level):
		lost = true
		chasing = false
		box_t = 0.0
		return &"lost"
	box_t = box_t + delta if boxed(speed, gap) else 0.0
	if box_t >= BOX_TIME:
		box_t = 0.0
		return &"boxed"
	return ev

## Back to no chase at all (heat fell below Wanted, or a bust).
func reset() -> void:
	out_of_sight = 0.0
	lost = false
	box_t = 0.0
	chasing = false
