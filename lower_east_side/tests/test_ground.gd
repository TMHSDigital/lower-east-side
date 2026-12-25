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

	var glow := StreetGlow.new(Rect2(0, 0, 100, 100))
	glow.add(Vector2(50, 50), 12.0, Color(1, 0.6, 0.2))
	t._check(glow.at(Vector2(50, 50)).r > glow.at(Vector2(56, 50)).r and glow.at(Vector2(80, 50)).r == 0.0, "a lamp's light falls off and ends")
	t._finished.append(GROUP)
