extends RefCounted
## The walls of the houses are solid from the street, whichever way the map draws a house's outline.
## A solid triangle has one side only: turned the other way, a car stops at it, but no crash is
## reported, so it takes no damage and its speed keeps climbing (#131). A scrape along one is free.

const GROUP := "solid_walls"
const Builder := preload("res://scripts/city_builder.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const Cars := preload("res://scripts/cars.gd")
const DT := 1.0 / 60.0
const FRONT := Vector2(-586.95, 543.04)  # the shops under the bridge near Division Street
const OUT := Vector2(0.919, -0.395)

static func run(t: SceneTree) -> void:
	_both_ways(t)
	_whole_city(t)
	await _drive(t)
	t._finished.append(GROUP)

## Where the solid side of a triangle looks.
static func _side(v: PackedVector3Array, i: int) -> Vector3:
	return (v[i] - v[i + 2]).cross(v[i] - v[i + 1])

## One house, its outline run clockwise and then the other way: every wall, the roof and the low wall
## round the roof are solid on the side that is seen.
static func _both_ways(t: SceneTree) -> void:
	var outline := PackedVector2Array([Vector2(0, 0), Vector2(14, 0), Vector2(14, 11), Vector2(0, 11)])
	for turned in [false, true]:
		var pts := outline.duplicate()
		if turned:
			pts.reverse()
		var b = Builder.new()
		b._add_building(pts, {"height": "17"}, 4)
		var f = b._building_faces.values()[0]
		var bad := 0
		var low := 0
		for i in range(0, f.verts.size(), 3):
			var side := _side(f.verts, i)
			if side.length() > 0.0002 and side.dot(f.normals[i]) <= 0.0:
				bad += 1
			if absf(f.normals[i].y) < 0.1 and f.verts[i].y > 1.0:
				low += 1
		t._check(bad == 0 and low > 0, "a house drawn %s is solid from outside, the wall round its roof from inside (%d of %d the wrong way)" % ["the other way round" if turned else "clockwise", bad, f.verts.size() / 3])

static func _key(a: Vector2, b: Vector2) -> Array:
	var p := Vector2i((a * 100.0).round())
	var q := Vector2i((b * 100.0).round())
	return [p, q] if p < q else [q, p]

static func _whole_city(t: SceneTree) -> void:
	var b = t.les().builder
	var sides := {}
	for tile in b.tiles.values():
		var body: Node = tile.get_node_or_null("Walls")
		if body == null:
			continue
		var v: PackedVector3Array = body.get_child(0).shape.get_faces()
		for i in range(0, v.size(), 3):
			var side := _side(v, i)
			if minf(v[i].y, minf(v[i + 1].y, v[i + 2].y)) < 0.5 and absf(side.y) < 0.01 and v[i].y == v[i + 1].y:
				sides.get_or_add(_key(Vector2(v[i].x, v[i].z), Vector2(v[i + 1].x, v[i + 1].z)), []).append(Vector2(side.x, side.z))
	var found := 0
	var bad := []
	for e in b.shop_edges:
		var here: Array = sides.get(_key(e[0], e[1]), [])
		found += 1 if not here.is_empty() else 0
		if not here.is_empty() and not here.any(func(s): return s.dot(e[2]) > 0.0):
			bad.append(((e[0] + e[1]) * 0.5).round())
	t._check(found > b.shop_edges.size() * 0.95 and bad.is_empty(), "every shop front in the city is solid from the street (%d looked at, %d not: %s)" % [found, bad.size(), bad.slice(0, 4)])

## A car against the real walls there, on a flat street.
static func _drive(t: SceneTree) -> void:
	var b = t.les().builder
	var walls := StaticBody3D.new()
	for tile in b.tiles.values():
		var body: Node = tile.get_node_or_null("Walls")
		if body != null and body.get_child(0).shape.get_faces().size() > 0 and tile.name == "Tile_-4_3":
			var cs := CollisionShape3D.new()
			cs.shape = body.get_child(0).shape
			walls.add_child(cs)
	t._check(walls.get_child_count() == 1, "the shops by Division Street are where they were")
	var street := CollisionShape3D.new()
	street.shape = BoxShape3D.new()
	street.shape.size = Vector3(300, 1, 300)
	street.position = Vector3(FRONT.x, -0.5, FRONT.y)
	walls.add_child(street)
	t.root.add_child(walls)
	var out := Vector3(OUT.x, 0, OUT.y).normalized()
	var front := Vector3(FRONT.x, 0, FRONT.y)
	# How far out, the gas, how far off straight, how fast it already is, and what it is called.
	for way in [[7.0, 1.0, 0.0, 12.0, "straight in"], [7.0, 1.0, 35.0, 12.0, "at an angle"], [5.0, 1.0, 0.0, 0.0, "from a stand"], [6.0, -1.0, 0.0, 7.5, "in reverse"]]:
		var from := out.rotated(Vector3.UP, deg_to_rad(way[2]))
		var nose: Vector3 = -from * signf(way[1])
		var c := await _car(t, front + from * way[0], nose, -from * way[3])
		var fast := 0.0
		for i in 150:
			var p := c.global_position
			c.drive_input(way[1], 0.0, false, DT)
			await t.physics_frame
			if absf(c.speed) > 2.0 and Vector2(c.global_position.x - p.x, c.global_position.z - p.z).length() < 0.2 * DT:
				fast += DT
		t._check(c.health < 99.0 and fast < 0.1, "a car driven into them %s takes damage (%.0f left), and its speed never climbs while it stands (%.1f s)" % [way[4], c.health, fast])
		t._check((c.global_position - front).dot(out) > 0.9, "and it stays outside")
		c.free()
	# Along the wall, the nose turned a little toward it.
	var along := out.cross(Vector3.UP)
	var cost := []
	var least := INF
	for turn: float in [0.03, 0.06, 0.1, 0.2]:
		for pace: float in [6.0, 9.0, 12.0]:
			var nose := (along - out * turn).normalized()
			var c := await _car(t, front + out * 1.5 - along * 9.0, nose, nose * pace)
			var start := c.global_position
			for i in 90:
				c.drive_input(0.35, 0.0, false, DT)
			least = minf(least, (c.global_position - start).dot(along))
			if c.health < 100.0:
				cost.append("%.2f at %.0f m/s: %.1f" % [turn, pace, 100.0 - c.health])
			c.free()
	t._check(cost.is_empty() and least > 6.0, "scraping along the wall costs nothing, and the car goes on (at least %.0f m; %s)" % [least, cost])
	# The harder it goes in, the more it costs: by the angle, and never as much as head-on by chance.
	var by_angle := []
	for turn in [0.0, 30.0, 50.0, 70.0, 80.0]:
		var way := (-out).rotated(Vector3.UP, deg_to_rad(turn))
		var c := await _car(t, front - way * minf(6.0 / cos(deg_to_rad(turn)), 9.0), way, way * 12.0)
		for i in 60:
			c.drive_input(0.5, 0.0, false, DT)
		by_angle.append(snappedf(100.0 - c.health, 0.1))
		c.free()
	var falls: bool = by_angle[0] > 15.0 and by_angle[1] > 10.0 and by_angle[4] < 1.0
	for i in 4:
		falls = falls and by_angle[i] > by_angle[i + 1]
	t._check(falls, "a crash costs less the flatter the angle: %s" % [by_angle])
	walls.free()

static func _car(t: SceneTree, at: Vector3, nose: Vector3, going: Vector3) -> CharacterBody3D:
	var c: CharacterBody3D = DrivableCar.new()
	c.model = Cars.make("sedan88")
	c.transform = Transform3D(Basis(Vector3.UP, atan2(nose.x, nose.z)), Vector3(at.x, -0.09, at.z))
	t.root.add_child(c)
	c.set_physics_process(false)
	await t.physics_frame
	await t.physics_frame
	c.velocity = going
	return c
