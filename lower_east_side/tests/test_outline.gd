extends RefCounted
## Where the playable area ends (scripts/world/outline.gd): the whole neighbourhood is in,
## Houston St's far side and the river are out, and whoever is outside is put back at the
## nearest point inside. Also that the player, cars and traffic all keep to it.

const GROUP := "outline"
const Outline := preload("res://scripts/world/outline.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const CityBuilder := preload("res://scripts/city_builder.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const Player := preload("res://scripts/player.gd")

static func run(t: SceneTree) -> void:
	WorldData.forget()
	_area(t)
	_nearest(t)
	_touches(t)
	_corners(t)
	_limits(t)
	t._finished.append(GROUP)

static func _area(t: SceneTree) -> void:
	var b := CityBuilder.new()
	t._check(Outline.contains(Vector2.ZERO), "the old middle")
	for id in PlaceCatalog.ids():
		t._check(Outline.contains(WorldData.place(id).xz), "%s is inside" % id)
	t._check(WorldData.tag_gates().all(func(g): return Outline.contains(g.stand)), "every tag gate is inside")
	t._check(Outline.contains(b.to_local_xz(40.7125, -73.9900)), "Two Bridges is in")
	t._check(not Outline.contains(b.to_local_xz(40.7240, -73.9800)), "north of Houston is out")
	t._check(not Outline.contains(b.to_local_xz(40.7120, -73.9700)), "the river is out")
	# Every corner of the first map's box, whose saves can hold any point in it.
	var m1: Rect2 = b.m1_box()
	var out := []
	for k in 200:
		var f := fposmod(k * 0.02, 1.0)
		var p: Vector2 = [m1.position + Vector2(f * m1.size.x, 0), m1.end - Vector2(f * m1.size.x, 0),
			m1.position + Vector2(0, f * m1.size.y), m1.end - Vector2(0, f * m1.size.y)][k / 50]
		if not Outline.contains(p, 0.2):
			out.append(p)
	t._check(out.is_empty(), "the first map's whole box is in (%s)" % [out.slice(0, 3)])
	var area := 0.0
	for i in Outline.POLY.size():
		area += Outline.POLY[i].cross(Outline.POLY[(i + 1) % Outline.POLY.size()]) * 0.5
	t._check(absf(area) > 2.3e6 and absf(area) < 2.8e6, "it is about 2.5 square kilometres (%.2f)" % (absf(area) / 1e6))
	t._check(Geometry2D.triangulate_polygon(Outline.POLY).size() == (Outline.POLY.size() - 2) * 3, "its line never crosses itself")
	var from := Outline.POLY.find(Outline.SHORE[0])
	t._check(from >= 0 and Outline.POLY.slice(from, from + Outline.SHORE.size()) == Outline.SHORE, "the shore is one stretch of it")
	t._check(Outline.POLY == PackedVector2Array(Outline.POLY) and Outline.bounds().has_point(Outline.POLY[5]), "and bounds() goes round it")

static func _nearest(t: SceneTree) -> void:
	t._check(Outline.nearest_inside(Vector2(10, 20)) == Vector2(10, 20), "a point inside stays where it is")
	var bad := []
	for x in range(-1600, 1601, 80):
		for y in range(-900, 1601, 80):
			var p := Vector2(x, y)
			var q := Outline.nearest_inside(p)
			if not Outline.contains(q) or (Outline.contains(p) and q != p):
				bad.append(p)
	t._check(bad.is_empty(), "from anywhere, the nearest point inside is inside (not %s)" % [bad.slice(0, 3)])
	var sq := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)])
	t._check(Outline.nearest_within(sq, Vector2(150, 50)).distance_to(Vector2(100, 50)) < 0.1, "straight back to the line")
	t._check(Outline.nearest_within(sq, Vector2(150, 150)).distance_to(Vector2(100, 100)) < 0.1, "or to the corner")
	t._check(Outline.within(sq, Vector2(105, 50), 6.0) and not Outline.within(sq, Vector2(105, 50), 4.0), "a margin reaches past the line")
	t._check(Outline.within(sq, Vector2(90, 50), -9.0) and not Outline.within(sq, Vector2(90, 50), -11.0), "a negative one stays back from it")
	t._check(Outline.within(PackedVector2Array(), Vector2(9e5, 0)), "with no outline there is no edge")

static func _touches(t: SceneTree) -> void:
	t._check(Outline.touches(PackedVector2Array([Vector2(0, 0), Vector2(9000, 0)])), "a street that leaves is partly in")
	t._check(Outline.touches(PackedVector2Array([Vector2(200, -3000), Vector2(200, 3000)])), "so is one that only passes through")
	t._check(not Outline.touches(PackedVector2Array([Vector2(900, -900), Vector2(1200, -900)])), "one north of Houston isn't")

## Geometry2D.is_point_in_polygon() draws a line from the point to one far off, and miscounts now
## and then when that line runs through a corner of the polygon: a car in the middle of a street
## was "outside" for a step and landed on the promenade. So every point on those lines is tried.
static func _corners(t: SceneTree) -> void:
	var box := Outline.bounds()
	var far := box.end + box.size * Vector2(1.221313, 1.512312)  # as in core/math/geometry_2d.h
	var tried := 0
	var wrong := []
	var moved := []
	for corner in Outline.POLY:
		var way := (corner - far).normalized()
		for k in 3000:
			var p: Vector2 = corner + way * (3.0 + k * 0.37)
			if not box.has_point(p):
				break
			var side := way.orthogonal() * 0.5
			if not (Geometry2D.is_point_in_polygon(p + side, Outline.POLY) and Geometry2D.is_point_in_polygon(p - side, Outline.POLY)):
				continue
			if Outline._on_edge(Outline.POLY, p).distance_to(p) < 1.0:
				continue
			tried += 1
			if not Outline.contains(p):
				wrong.append(p)
			if DrivableCar.inside_edge(p, Outline.POLY) != p:
				moved.append(p)
	t._check(tried > 10000 and wrong.is_empty(), "no point well inside counts as outside (%d of %d: %s)" % [wrong.size(), tried, wrong.slice(0, 3)])
	t._check(moved.is_empty(), "so no car is put back from the middle of the map (%d)" % moved.size())

static func _limits(t: SceneTree) -> void:
	var sq := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(100, 100), Vector2(0, 100)])
	t._check(DrivableCar.inside_edge(Vector2(500, 50), sq).distance_to(Vector2(100, 50)) < 0.1
		and DrivableCar.inside_edge(Vector2(500, 50), PackedVector2Array()) == Vector2(500, 50), "a driven car is held at the outline")
	# Walking into the river: held at the line, no speed outwards, sliding along it still.
	var held: Array = Player.keep_in(Vector3(130, 0.5, 40), Vector3(5, -1, 3), sq)
	t._check(absf(held[0].x - 100.0) < 0.1 and held[0].z == 40.0 and held[0].y == 0.5, "the player is held at the outline (%s)" % held[0])
	t._check(absf(held[1].x) < 0.01 and is_equal_approx(held[1].z, 3.0) and held[1].y == -1.0, "and slides along it (%s)" % held[1])
	held = Player.keep_in(Vector3(50, 0.5, 40), Vector3(5, 0, 3), sq)
	t._check(held[0] == Vector3(50, 0.5, 40) and held[1] == Vector3(5, 0, 3), "inside, nothing changes")
	# A carjacked car comes back inside, away from the player but not at the far end of the map.
	var car: Node = TrafficCar.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.bounds = PackedVector2Array([Vector2(-10, -10), Vector2(3000, -10), Vector2(3000, 10), Vector2(-10, 10)])
	var pts := PackedVector2Array()
	for x in range(0, 6001, 50):
		pts.append(Vector2(x, 0))
	car.network = [{"pts": pts, "w": 10.0}]
	var far := []
	for i in 60:
		car.respawn_away(Vector2(1000, 0))
		var d := absf(car.global_position.x - 1000.0)
		if d < TrafficCar.RESPAWN_AWAY - 5.0 or d > TrafficCar.RESPAWN_REACH + 5.0:
			far.append(car.global_position.x)
	t._check(far.is_empty(), "a carjacked car re-enters 120 to 450 m away (not at %s)" % [far.slice(0, 3)])
	car.respawn_away(Vector2(9000, 0))
	t._check(car.global_position.x <= 3000.0, "with no street that near, anywhere inside")
	car.free()
