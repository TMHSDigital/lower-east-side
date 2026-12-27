extends RefCounted
## The ground (world/ground.gd) and what stands on it (world/dressing.gd): the baked map of the
## streets belongs to the map in data/, the roadway lies a curb below the sidewalk, and parked
## cars keep off crossings, doors and the lanes that traffic drives in.

const GROUP := "ground"
const Ground := preload("res://scripts/world/ground.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const StreetGlow := preload("res://scripts/world/street_glow.gd")
const Signs := preload("res://scripts/signs.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const START := Vector2(-213, -152)

static func run(t: SceneTree) -> void:
	var b = t.les().builder
	var g = b.ground
	t._check(g.baked, "data/streets.bin was baked from the streets of data/les.json (if not: tools/test.ps1 -BakeWorld)")
	var mid := 0
	for s in b.street_samples:
		mid += 1 if g.to_curb(s.p) > 0.0 and g.height(s.p) < -0.05 else 0
	t._check(mid > b.street_samples.size() * 0.98, "the middle of a street is roadway, below the sidewalk (%d of %d)" % [mid, b.street_samples.size()])
	t._check(g.manholes().size() > 100, "there are manholes in it (%d)" % g.manholes().size())

	var d: Node3D = Dressing.new()
	d.setup(b, Signs.shop_fronts(b.roads, b.shop_edges), [Vector3(START.x, START.y, 4.0)])
	t.root.add_child(d)
	d.set_process(false)
	d.finish(START)
	var cars := d.find_children("*", "StaticBody3D", true, false).filter(func(n): return n.collision_layer == Dressing.LAYER)
	var close := []
	var off := []
	for c in cars:
		var p := Vector2(c.global_position.x, c.global_position.z)
		if p.distance_to(START) < 4.0:
			close.append(p)
		if g.to_curb(p) > 0.0 and g.to_curb(p) > 1.9:  # its middle: half a car and a little from the curb
			off.append(p.round())
	t._check(cars.size() > 40, "cars are parked round the start (%d)" % cars.size())
	t._check(close.is_empty() and off.is_empty(), "at the curb, not out in the lanes, and not where they were kept off (%s %s)" % [close, off.slice(0, 5)])
	d.clear_around(Vector2(cars[0].global_position.x, cars[0].global_position.z), 3.0)
	t._check(cars[0].is_queued_for_deletion(), "one makes room for a car the game needs there")
	t._check(DrivableCar.SOLID & Dressing.LAYER != 0, "a driven car hits them")
	var spot: Vector3 = cars[1].global_position
	d.free()

	# Someone who wakes up across town must not find a bare street: what is near is dressed in the
	# same frame, the nearest first, and the rest soon after.
	var who := Node3D.new()
	t.root.add_child(who)
	who.position = Vector3(300, 0, 500)
	d = Dressing.new()
	d.setup(b, [], [])
	t.root.add_child(d)
	d.set_process(false)
	d.player = who
	d.finish(Vector2(300, 500))
	d._process(0.016)
	who.position = Vector3(START.x, 0, START.y)
	d._process(0.016)
	var bare: Array = d._jobs.filter(func(j): return Dressing.Tiles.gap(j[0], START) < Dressing.AT_ONCE)
	var parked := d.find_children("*", "StaticBody3D", true, false).filter(func(n): return Vector2(n.global_position.x, n.global_position.z).distance_to(START) < 80.0)
	t._check(bare.is_empty() and parked.size() > 5, "after a jump the street is dressed at once (%d parked near, %d jobs left near)" % [parked.size(), bare.size()])
	d.free()
	who.free()

	var stealable := Node3D.new()  # one the player can take, where a car was parked before
	stealable.position = spot
	stealable.add_to_group("parked_cars")
	t.root.add_child(stealable)
	d = Dressing.new()
	d.setup(b, [], [])
	t.root.add_child(d)
	d.set_process(false)
	d.finish(Vector2(spot.x, spot.z))
	var boxed := d.find_children("*", "StaticBody3D", true, false).filter(func(n): return n.global_position.distance_to(spot) < 12.0)
	t._check(boxed.is_empty(), "nothing is parked so near a car to steal that it can't be driven off (%d)" % boxed.size())
	d.free()
	stealable.free()

	# What the player walks up to from the street has a way in: the tables, doors and gates of the
	# baked places, and a job's place that comes up later.
	var spots := []
	var baked: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/places.json"))
	for id in baked.places:
		if baked.places[id].has("to_street") and id != "start":
			spots.append(Vector2(baked.places[id].xz[0], baked.places[id].xz[1]))
	for g8 in baked.tag_gates:
		spots.append(Vector2(g8.stand[0], g8.stand[1]))
	var before := _in_the_way(t, b, spots, [])
	t._check(before.size() > 0, "without it, cars are parked in front of some (%s)" % [before])
	var after := _in_the_way(t, b, spots, spots)
	t._check(spots.size() > 15 and after.is_empty(), "no car is parked in front of a door, a table or a tag gate (%d looked at, %s)" % [spots.size(), after])
	d = Dressing.new()
	d.setup(b, [], [])
	t.root.add_child(d)
	d.set_process(false)
	var on: Vector2 = Vector2.INF  # a car, and the sidewalk beside it
	d.finish(START)
	for c in d.find_children("*", "StaticBody3D", true, false):
		var at := Vector2(c.position.x, c.position.z)
		if g.to_curb(at) > 0.0:
			on = at + (at - Dressing.way_out(b.street_samples, at)).normalized() * 3.5
			break
	who = Node3D.new()
	t.root.add_child(who)
	who.position = Vector3(on.x + 400.0, 0, on.y)
	d.player = who
	d.keep_way(on)
	t._check(d.find_children("*", "StaticBody3D", true, false).filter(func(n): return n.collision_layer == Dressing.LAYER and not n.is_queued_for_deletion() and Dressing.in_way(Vector2(n.position.x, n.position.z), on, d._ways[on])).is_empty(),
		"a job's place gets its way in when the job comes up")
	d.free()
	who.free()

	var glow := StreetGlow.new(Rect2(0, 0, 100, 100))
	glow.add(Vector2(50, 50), 12.0, Color(1, 0.6, 0.2))
	t._check(glow.at(Vector2(50, 50)).r > glow.at(Vector2(56, 50)).r and glow.at(Vector2(80, 50)).r == 0.0, "a lamp's light falls off and ends")
	_bent_lamp(t)
	_edge(t)
	t._finished.append(GROUP)

## A lamp that a car bends takes its light along, and brings it back.
static func _bent_lamp(t: SceneTree) -> void:
	var lamps := preload("res://scripts/street_lights.gd").new()
	t.root.add_child(lamps)
	lamps.build([{"p": Vector2(50, 50), "to_road": Vector2(0, 1)}])
	var glow := StreetGlow.new(Rect2(0, 0, 100, 100))
	var was: Vector3 = lamps.heads[0]
	glow.add(Vector2(was.x, was.z), lamps.POOL, lamps.WARM, lamps.POOL_LIGHT)
	glow.give([])
	lamps.pools = glow
	var straight := Transform3D(Basis(), Vector3(50, 0, 50))
	var bent := Transform3D(Basis(Vector3(0, 0, 1), 1.0), Vector3(50, 0, 50))
	var before := glow.at(Vector2(was.x, was.z))
	var posts: MultiMeshInstance3D = lamps._posts.get_child(0)
	var tops: MultiMeshInstance3D = lamps._heads.get_child(0)
	lamps._draw_at(bent, posts, 0, tops, 0)
	lamps._follow(1.0)
	var now: Vector3 = lamps.heads[0]
	t._check(now.distance_to(bent * Vector3(0, lamps.HEIGHT - 0.25, lamps.ARM)) < 0.01 and lamps.nearest(now, 1) == [now], "the light hangs where the bent lamp's head is")
	t._check(glow.at(Vector2(now.x, now.z)).r > glow.at(Vector2(was.x, was.z)).r + 0.1, "and falls on the ground under it")
	var shown: Image = glow._picture
	var c := Vector2i((Vector2(now.x, now.z) / glow.CELL).floor())
	t._check(absf(shown.get_pixelv(c).r - glow.at(Vector2(now.x, now.z)).r) < 0.02, "in the map the shaders look at, too")
	lamps._draw_at(straight, posts, 0, tops, 0)
	lamps._follow(1.0)
	t._check(lamps.heads[0].distance_to(was) < 0.001 and absf(glow.at(Vector2(was.x, was.z)).r - before.r) < 0.001, "a lamp that stands again has its light back")
	lamps.free()

## The sidewalk's edge is smoothed by the engine's alpha edge, which gives half of every pixel away
## near the camera if the share comes out of anything but the way to the curb: at the curb itself
## the ALPHA has to be the threshold and the edge together, and go on rising from there.
static func _edge(t: SceneTree) -> void:
	var code := FileAccess.get_file_as_string("res://shaders/sidewalk.gdshader")
	var at := func(what: String) -> float:
		var m := RegEx.create_from_string(what + " = ([0-9.]+)").search(code)
		return m.get_string(1).to_float() if m else -1.0
	t._check(is_equal_approx(at.call("ALPHA"), at.call("ALPHA_SCISSOR_THRESHOLD") + at.call("ALPHA_ANTIALIASING_EDGE")),
		"the sidewalk covers half of a pixel on the curb's line and all of one inside it")
	t._check(code.contains("ALPHA = 0.5 + o * "), "its ALPHA goes on rising with the way to the curb")

## Which of `spots` have a car or a fence across the way to them, when `ways` are kept free.
static func _in_the_way(t: SceneTree, b, spots: Array, ways: Array) -> Array:
	var d: Node3D = Dressing.new()
	d.setup(b, [], spots.map(func(p): return Vector3(p.x, p.y, 4.0)), ways)
	t.root.add_child(d)
	d.set_process(false)
	var out := []
	for p: Vector2 in spots:
		d.finish(p)
		var to: Vector2 = Dressing.way_out(b.street_samples, p)
		for n in d.find_children("*", "StaticBody3D", true, false):
			if n.collision_layer == Dressing.LAYER and not n.is_queued_for_deletion() and Dressing.in_way(Vector2(n.position.x, n.position.z), p, to):
				out.append(p.round())
				break
	d.free()
	return out
