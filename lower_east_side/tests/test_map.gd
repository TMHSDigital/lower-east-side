extends RefCounted
## The bundled map (data/les.json): the whole Lower East Side, from Houston St and the
## Bowery to the river and the Brooklyn Bridge, joined to M1's blocks, which are as they
## were. It must still build fast, the player must still start on the first, busy blocks
## around Delancey, Rivington and Orchard, and no street may run through a building (#100).
## (That every catalog place still finds a spot needs physics; the autotest checks it with
## "<id> was placed".)

const GROUP := "map"
const CityBuilder := preload("res://scripts/city_builder.gd")
const Outline := preload("res://scripts/world/outline.gd")
const StreetTrim := preload("res://scripts/world/street_trim.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const DriveRoute := preload("res://scripts/debug/drive_route.gd")
const ROUTE := 500.0  # metres a car must be able to go on for
const STATION := 812691071  # the subway station under Delancey St and Essex St, mapped as a building

static func run(t: SceneTree) -> void:
	var les: Dictionary = t.les()
	var data: Dictionary = les.data
	var cb: CityBuilder = les.builder
	var ms: int = les.ms
	var stats: Dictionary = cb.stats
	t._check(stats.buildings > 1800 and stats.buildings < 2600, "the whole neighbourhood (%d)" % stats.buildings)
	t._check(ms < 6000, "parsing and building the map takes under 6 s (%d ms)" % ms)
	var size: Vector2 = cb.bmax - cb.bmin
	t._check(size.x > 2200.0 and size.y > 1500.0, "the buildings span the whole outline (%.0f x %.0f m)" % [size.x, size.y])
	_data(t, data, cb)
	_streets(t, cb)
	_bridges(t, data, cb)
	_old_blocks(t, cb)
	_station(t, data, cb)
	_start(t, cb)
	_lanes(t, data, cb)
	_routes(t, cb)
	t._finished.append(GROUP)

## The file itself: no way twice, nothing far outside, nothing drawn on top of anything else.
static func _data(t: SceneTree, data: Dictionary, cb) -> void:
	var ids := {}
	var out := 0
	var middles := {}
	var twice := []
	for el in data.elements:
		if ids.has(el.id):
			twice.append(el.id)
		ids[el.id] = true
		var pts: PackedVector2Array = cb._way_points(el.geometry)
		if not Outline.touches(pts):
			out += 1
		if el.tags.has("building"):
			var mid := Rect2(pts[0], Vector2.ZERO)
			for p in pts:
				mid = mid.expand(p)
			var key := Vector2i(mid.get_center().round())
			if middles.has(key) and absf(middles[key] - mid.get_area()) < 5.0:
				twice.append(el.id)
			middles[key] = mid.get_area()
	t._check(twice.is_empty(), "no way is in the map twice (%s)" % [twice.slice(0, 5)])
	t._check(out == 0, "every way is at least partly in the outline (%d aren't)" % out)

	# What the game asks for when the file is missing: the box round the outline.
	var nw: Vector2 = cb.to_lat_lon(Outline.bounds().position)
	var se: Vector2 = cb.to_lat_lon(Outline.bounds().end)
	t._check(cb.to_local_xz(nw.x, nw.y).distance_to(Outline.bounds().position) < 0.5, "a point goes to degrees and back")
	var q: String = load("res://scripts/map_data.gd").query(se.x, nw.y, nw.x, se.y)
	t._check(se.x < nw.x and nw.y < se.y and q.count("(%f,%f,%f,%f)" % [se.x, nw.y, nw.x, se.y]) == 4 and q.contains("highway") and q.contains("building"),
		"the download asks for the whole outline (%s)" % q)

static func _streets(t: SceneTree, cb) -> void:
	var names := {}
	for s in cb.sign_spots:
		names[s.name] = true
	var wanted := ["Delancey Street", "Rivington Street", "Orchard Street", "Essex Street", "Grand Street", "Clinton Street",
		"Bowery", "East Broadway", "Henry Street", "Madison Street", "Cherry Street", "Canal Street", "Division Street",
		"Columbia Street", "Chrystie Street", "Catherine Street"]
	var missing := wanted.filter(func(n): return not names.has(n))
	t._check(missing.is_empty(), "the first blocks' streets and the new ones are on the map (missing %s)" % [missing])
	t._check(cb.street_samples.all(func(s): return Outline.contains(s.p, 0.1)), "every street sample is in the outline")
	t._check(cb.traffic_paths.all(func(tp): return Array(tp.pts).all(func(p): return Outline.contains(p, 0.1))), "and so is every traffic path")

## The bridges come later: until then no traffic goes out on one.
static func _bridges(t: SceneTree, data: Dictionary, cb) -> void:
	var paths := {}
	for tp in cb.traffic_paths:
		for p in tp.pts:
			paths[Vector2i(p.round())] = true
	var on := []
	var bridges := 0
	for el in data.elements:
		if el.tags.get("bridge") == "yes" and el.tags.get("highway") == "primary":
			bridges += 1
			for p in cb._way_points(el.geometry).slice(1, -1):
				if paths.has(Vector2i(p.round())):
					on.append(p)
	t._check(bridges > 5 and cb.traffic_paths.size() > 400 and on.is_empty(), "no traffic goes up on the %d bridge ways (%s)" % [bridges, on.slice(0, 3)])

## M1's streets are where the zones were cut from; the new map loses none of them (only
## ends of a few driveways, under buildings) and gains nothing on top of them. But for the
## way up to the Williamsburg Bridge, which is closed (test_waterfront.gd).
static func _old_blocks(t: SceneTree, cb) -> void:
	var src: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/streets_m1.json"))
	var box: Rect2 = cb.m1_box().grow(-20.0)
	var old := RoadGrid.new()
	for s in src.segs:
		old.segs.append([Vector2(s[0], s[1]), Vector2(s[2], s[3]), float(s[4])])
	old.build()
	var added := []
	for s in cb.street_samples:
		if box.has_point(s.p) and not old.on_road(s.p, 0.1):
			added.append(s.p)
	t._check(added.is_empty(), "no street is new inside the first map (%s)" % [added.slice(0, 3)])
	var closed: Array = Waterfront.kept_clear()
	var shut := 0
	var lost := 0
	var all := 0
	for s in old.segs:
		var mid: Vector2 = (s[0] + s[1]) * 0.5
		if box.has_point(mid):
			all += 1
			if not cb.roads.on_road(mid, 0.1):
				if closed.any(func(area): return Geometry2D.is_point_in_polygon(mid, area)):
					shut += 1
				else:
					lost += 1
	t._check(all > 300 and lost == 0, "the first map keeps its streets (%d of %d gone)" % [lost, all])
	t._check(shut == 2, "but for the two ways on to the Williamsburg Bridge (%d)" % shut)

## The station under Delancey and Essex isn't a building on the street: both go on over it,
## all the way, and so does the traffic.
static func _station(t: SceneTree, data: Dictionary, cb) -> void:
	var over := Rect2()
	var lines := {"Delancey Street": [], "Essex Street": []}
	for el in data.elements:
		var pts: PackedVector2Array = cb._way_points(el.geometry)
		if el.id == STATION:
			over = StreetTrim.box_of(pts).grow(30.0)
		elif lines.has(el.tags.get("name")) and cb.ROAD_WIDTHS.get(el.tags.get("highway"), 0.0) >= 9.0:
			lines[el.tags.name].append(pts)
	t._check(over.size.x > 200.0 and over.size.y > 200.0, "the station is in the map file (%s)" % over)
	for street in lines:
		var gone := []
		var idle := []
		var n := 0
		for pts in lines[street]:
			for i in pts.size() - 1:
				var steps := maxi(1, int(pts[i].distance_to(pts[i + 1]) / 3.0))
				for k in steps + 1:
					var p: Vector2 = pts[i].lerp(pts[i + 1], float(k) / steps)
					if not over.has_point(p):
						continue
					n += 1
					if not cb.roads.on_road(p, 0.1):
						gone.append(p.round())
					if not cb.traffic_paths.any(func(tp): return _off(p, tp.pts) < 0.5):
						idle.append(p.round())
		t._check(n > 60 and gone.is_empty(), "%s goes on over the station (%d of %d points gone, %s)" % [street, gone.size(), n, gone.slice(0, 3)])
		t._check(idle.is_empty(), "with traffic all along it (none at %d points, %s)" % [idle.size(), idle.slice(0, 3)])
	for run in [["Delancey Street", Vector2(-130, 20), Vector2(110, 122)], ["Delancey Street", Vector2(90, 138), Vector2(-150, 31)],
			["Essex Street", Vector2(-119, 147), Vector2(-26, -90)], ["Essex Street", Vector2(-26, -90), Vector2(-119, 147)]]:
		var from: Vector2 = run[1]
		var to: Vector2 = run[2]
		var route := DriveRoute.along_streets(cb.traffic_paths, from, (to - from).normalized(), from.distance_to(to) + 20.0)
		var strayed := Array(route).filter(func(p): return over.has_point(p) and not lines[run[0]].any(func(pts): return _off(p, pts) < 6.0))
		t._check(route.size() > 2 and _off(to, route) < 8.0 and strayed.is_empty(), "a car drives straight along %s from %s to %s (%.0f m off, %s)" % [run[0], from, to, _off(to, route), strayed.slice(0, 3)])

## How far a point is from a line.
static func _off(p: Vector2, line: PackedVector2Array) -> float:
	var best := INF
	for i in line.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])))
	return best

static func _start(t: SceneTree, cb) -> void:
	var anchor: Vector2 = cb.start_anchor()
	var max_d: float = PlaceCatalog.by_id("start").max_d
	var near: Array = cb.spawn_candidates.filter(func(p): return p.distance_to(anchor) < max_d)
	t._check(near.size() >= 10, "there are start spots near the anchor (%d)" % near.size())
	t._check(anchor.length() > 50.0 and cb.m1_box().has_point(anchor), "the start is on the first map's blocks, not just the origin")

## No street sample and no traffic path point lies inside a footprint, and nor does either
## lane, all the way along.
static func _lanes(t: SceneTree, data: Dictionary, cb) -> void:
	var prints := []
	for el in data.elements:
		if el.tags.has("building") and not el.tags.building in ["roof", "canopy", "carport"] and not StreetTrim.is_underground(el.tags):
			prints.append(cb._way_points(el.geometry))
	var index := StreetTrim.index_of(prints)
	var bad: Array = cb.street_samples.filter(func(s): return StreetTrim.inside(s.p, index)).map(func(s): return s.p)
	t._check(cb.street_samples.size() > 1500 and bad.is_empty(), "no street sample is in a building (%d samples, %s)" % [cb.street_samples.size(), bad.slice(0, 3)])
	var walls := []
	for tp in cb.traffic_paths:
		for p in tp.pts:
			if StreetTrim.inside(p, index):
				walls.append(p)
		var lane := TrafficCar.lane_of(tp.w * 0.5)
		for i in tp.pts.size() - 1:
			var a: Vector2 = tp.pts[i]
			var b: Vector2 = tp.pts[i + 1]
			var n := maxi(1, int(a.distance_to(b) / 2.0))
			var side := (b - a).orthogonal().normalized() * lane
			for k in n:
				var p := a.lerp(b, (k + 0.5) / n)
				if StreetTrim.inside(p + side, index) or StreetTrim.inside(p - side, index):
					walls.append(p)
	t._check(walls.is_empty(), "no traffic path or lane goes through a wall (%d points, %s)" % [walls.size(), walls.slice(0, 3)])

## From every traffic path a car can go on for 500 m, either way (it may turn round):
## with the lanes clear (above), that means it always has somewhere to go on to.
static func _routes(t: SceneTree, cb) -> void:
	var car: Node = TrafficCar.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.network = cb.traffic_paths
	seed(100)
	# Up at East Houston St one street has others only halfway along it, where no car turns off.
	var shuttles := func(pts: PackedVector2Array) -> bool:
		car.path = pts
		var on := (pts[-1] - pts[-2]).normalized()
		var back := (pts[0] - pts[1]).normalized()
		return car._corner_options(pts[-1], on).is_empty() and car._corner_options(pts[0], back).is_empty()
	var stuck := []
	var turns := 0
	for i in range(0, cb.traffic_paths.size(), 4):
		var tp: Dictionary = cb.traffic_paths[i]
		var dir := 1 if i % 8 == 0 else -1
		car.start(tp.pts, tp.w * 0.5, 0 if dir == 1 else tp.pts.size() - 2, dir)
		var went := 0.0
		var steps := 0
		var seen := {}  # streets it has been on: there and back again is not getting anywhere
		while went < ROUTE and steps < 200:
			if not seen.has(car.path):
				seen[car.path] = true
				went += car._to_corner(ROUTE)
			car._next_street()
			steps += 1
		turns += steps
		if went < ROUTE and not shuttles.call(car.path):
			stuck.append(tp.pts[0])
	t._check(cb.traffic_paths.filter(func(tp): return shuttles.call(tp.pts)).size() <= 1, "at most one street only leads back along itself")
	t._check(stuck.is_empty(), "from every street a car gets %d m on, by streets it hasn't been on yet (not from %s; %d turns)" % [ROUTE, stuck.slice(0, 3), turns])
	car.free()
	randomize()
	# The scripted driver's routes go the way the traffic does too.
	var wrong := []
	var short := []
	for tp in cb.traffic_paths:
		if not tp.get("oneway", false):
			continue
		var on: Vector2 = tp.pts[1] - tp.pts[0]
		var route := DriveRoute.along_streets(cb.traffic_paths, tp.pts[0].lerp(tp.pts[1], 0.5), -on, 300.0)
		if route.size() < 2:
			short.append(tp.pts[0])
		elif (route[1] - route[0]).dot(on) < 0.0:
			wrong.append(tp.pts[0])
	t._check(wrong.is_empty() and short.is_empty(), "a scripted drive never goes the wrong way up a one-way street (at %s, no way at %s)" % [wrong.slice(0, 3), short.slice(0, 3)])
