extends RefCounted
## Finds spots for things along the streets: curbside spots against the building
## line, parking spots at the curb, and checks for open ground and clear air.
## Uses physics rays, so call it once the city's colliders are in the world.
## Random choices come from the caller's generator (world.gd's rng_for), so each
## place draws only from its own and nothing else can move it.

const World := preload("res://scripts/world/world.gd")

var world: World3D
var roads  # road_grid.gd
var street_samples: Array = []  # [{p: Vector2, dir: Vector2, w: float}]
var no_foot = null  # road_grid.gd of the roads nobody walks on (city_builder.gd's)
var origin := Vector2.ZERO  # distances in pick() and pick_parking() are measured from here

func _init(world_3d: World3D, road_grid, samples: Array) -> void:
	world = world_3d
	roads = road_grid
	street_samples = samples

func ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b)
	q.collision_mask = 1
	return world.direct_space_state.intersect_ray(q)

## True if nothing but the ground is at p (no building on top of it). Passing traffic
## shares layer 1 with the buildings (traffic_car.gd is an AnimatableBody3D on the
## default layer), but a car driving over a spot doesn't make it a building: by default
## the ray looks past traffic cars, so a walker's step, a build-time spot or the
## autotest's building check doesn't depend on where the traffic happens to be. The
## player is on that layer too, and is looked past the same way: a walker beside them
## isn't in a building (#98).
## `traffic_blocks` true keeps a traffic car or the player at p as blocking: for callers
## that put a body there which collides with them (a cop, a crew member), so it isn't
## spawned inside a passing car.
const MAX_SKIPS := 4  # traffic cars and the player looked past in one check (more never stack)

func is_open(p: Vector2, traffic_blocks := false) -> bool:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 150, p.y), Vector3(p.x, -1, p.y))
	q.collision_mask = 1  # buildings and ground; people (layer 2) are not "on top of" a spot
	var skip: Array[RID] = []
	for i in MAX_SKIPS + 1:
		q.exclude = skip
		var hit := world.direct_space_state.intersect_ray(q)
		if hit.is_empty() or hit.position.y < 0.5:
			return true
		var c = hit.get("collider")
		if traffic_blocks or not (c is Node) or not (c.is_in_group("traffic") or c.is_in_group("player")):
			return false
		skip.append(hit.rid)
	return false

## True if someone out walking can be at p: open ground, and not the FDR Drive or its ramps.
## A pavement can run along the edge of one of those.
func walkable(p: Vector2) -> bool:
	return is_open(p) and (no_foot == null or not no_foot.on_road(p, 0.4))

## True if a car fits at p lined up with `dir`: open sky above (no building, bridge or anything
## else over it) and nothing on the layers `mask` in a box of this size there but the bodies in `skip`.
static func room_for_car(world_3d: World3D, p: Vector2, dir: Vector2, size: Vector3, mask: int, skip: Array[RID]) -> bool:
	var space := world_3d.direct_space_state
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, 80.0, p.y), Vector3(p.x, 0.3, p.y), mask, skip)).is_empty():
		return false
	var box := BoxShape3D.new()
	box.size = size
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(Basis(Vector3.UP, atan2(dir.x, dir.y)), Vector3(p.x, 0.25 + size.y * 0.5, p.y))
	q.collision_mask = mask
	q.exclude = skip
	return space.intersect_shape(q, 1).is_empty()

func on_road(p: Vector2, margin: float) -> bool:
	return roads.on_road(p, margin)

func clearance(p: Vector2, r: float) -> int:
	# How many of 8 horizontal directions are free of walls within r metres.
	var free := 0
	for i in 8:
		var d := Vector2.RIGHT.rotated(i * PI / 4) * r
		if ray(Vector3(p.x, 1.0, p.y), Vector3(p.x + d.x, 1.0, p.y + d.y)).is_empty():
			free += 1
	return free

func plate_clear(p: Vector2, r: float) -> bool:
	# True if a street sign plate of radius r at p would not touch a wall.
	for i in 8:
		var d := Vector2.RIGHT.rotated(i * PI / 4) * r
		if not ray(Vector3(p.x, 3.75, p.y), Vector3(p.x + d.x, 3.75, p.y + d.y)).is_empty():
			return false
	return true

func curb_spot(s: Dictionary, side: float, gap: float):
	# Walk out from the road centre to the building line, then step back by gap.
	# Returns [spot, to_street] or null if there's no usable sidewalk.
	var perp: Vector2 = Vector2(-s.dir.y, s.dir.x) * side
	var c: Vector2 = s.p
	var hw: float = s.w * 0.5
	var hit := ray(Vector3(c.x, 1.0, c.y), Vector3(c.x + perp.x * (hw + 12), 1.0, c.y + perp.y * (hw + 12)))
	var line := hw + 6.0  # open lot: sit 6 m from the road centreline edge
	if not hit.is_empty():
		line = Vector2(hit.position.x, hit.position.z).distance_to(c)
	var dist := line - gap
	if dist < hw + 0.8:  # building flush with the road, no sidewalk
		return null
	var spot := c + perp * dist
	if not is_open(spot) or on_road(spot, 0.6):
		return null
	return [spot, -perp]

## A curbside spot for one place in places.gd, drawn only from that place's own
## generator. Same return as pick().
func pick_for(place_id: String, spec: Dictionary, used: Array):
	return pick(spec.min_d, spec.max_d, used, spec.spacing, spec.gap, spec.min_free, World.rng_for(place_id))

## A parking spot for one car, drawn only from that car's own generator (place_id is
## places.gd's car_id). spec is the "cars" entry. Same return as pick_parking().
func pick_parking_for(place_id: String, spec: Dictionary, used: Array, side: float):
	return pick_parking(spec.min_d, spec.max_d, used, spec.spacing, side, World.rng_for(place_id))

func pick(min_d: float, max_d: float, used: Array, spacing: float, gap: float, min_free: int, rng: RandomNumberGenerator, sides := [1.0, -1.0]):
	# A curbside spot min_d..max_d from origin, spacing away from every used spot.
	# Returns [distance, spot, street sample, to_street] and adds the spot to used, or null.
	var cands := []
	for s in street_samples:
		for side in sides:
			var r = curb_spot(s, side, gap)
			if r == null:
				continue
			var p: Vector2 = r[0]
			var d := p.distance_to(origin)
			if d < min_d or d > max_d:
				continue
			var ok := true
			for u in used:
				if p.distance_to(u) < spacing:
					ok = false
					break
			if ok and clearance(p, 1.2) >= min_free:
				cands.append([d, p, s, r[1]])
	if cands.is_empty():
		return null
	cands.sort_custom(func(a, b): return a[0] < b[0])
	var c = cands[rng.randi() % min(cands.size(), 4)]
	used.append(c[1])
	return c

func pick_parking(min_d: float, max_d: float, used: Array, spacing: float, side: float, rng: RandomNumberGenerator):
	# A parking spot at the curb. Returns [spot, street direction] and adds it to used, or null.
	var cands := []
	for s in street_samples:
		var perp := Vector2(-s.dir.y, s.dir.x) * side
		var p: Vector2 = s.p + perp * (s.w * 0.5 - 1.6)
		var d := p.distance_to(origin)
		if d < min_d or d > max_d or not is_open(p):
			continue
		var ok := true
		for u in used:
			if p.distance_to(u) < spacing:
				ok = false
				break
		if ok:
			cands.append([d, p, s.dir])
	if cands.is_empty():
		return null
	var c = cands[rng.randi() % cands.size()]
	used.append(c[1])
	return [c[1], c[2]]
