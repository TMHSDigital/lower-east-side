extends RefCounted
## The river side (scripts/world/waterfront.gd): you can walk to the river and drive to the
## Brooklyn Bridge, the bridges and the viaduct are scenery with room to pass under, nobody
## ends up in the water, and nobody but the player walks on the FDR Drive.

const GROUP := "waterfront"
const Waterfront := preload("res://scripts/world/waterfront.gd")
const Data := preload("res://scripts/catalog/waterfront.gd")
const CityBuilder := preload("res://scripts/city_builder.gd")
const StreetTrim := preload("res://scripts/world/street_trim.gd")
const Tiles := preload("res://scripts/world/tiles.gd")
const Outline := preload("res://scripts/world/outline.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const Placement := preload("res://scripts/placement.gd")
const DriveRoute := preload("res://scripts/debug/drive_route.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const PatrolCar := preload("res://scripts/patrol_car.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const EnterExit := preload("res://scripts/vehicles/enter_exit.gd")
const Player := preload("res://scripts/player.gd")
const Pigeons := preload("res://scripts/pigeons.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Courier := preload("res://scripts/courier.gd")
const StreetLights := preload("res://scripts/street_lights.gd")

const HOUSTON := Vector2(1006, 137)  # where the FDR's frontage road leads on to it
const FAR_STUB := 46189291  # a way named for the Manhattan Bridge that joins nothing

static func run(t: SceneTree) -> void:
	t.fast()
	var data: Dictionary = t.les().data
	var b: CityBuilder = t.les().builder
	var city: Node3D = t.les().city
	t.root.add_child(city)
	var saved := [DrivableCar.edge, DrivableCar.roads, Player.edge]
	DrivableCar.edge = Outline.POLY
	Player.edge = Outline.POLY
	DrivableCar.roads = b.roads
	await t.physics_frame
	await t.physics_frame
	var places := Placement.new(city.get_world_3d(), b.roads, b.street_samples)
	places.no_foot = b.no_foot
	_water(t, b)
	_crossings(t, b, places)
	_drive(t, data, b)
	_closed(t, b, city, places)
	_people(t, b, places)
	_saves(t, b, places)
	_way_up(t)
	_traffic(t, b)
	_flows(t, b)
	_chased(t, b)
	_shoreline(t, b, city)
	_joins(t, b)
	await _swims(t, b, city)
	await _rescues(t, b, city)
	await _up_the_ramps(t, city)
	await _by_the_railing(t, city)
	await _driver_runs(t, b, city, places)
	DrivableCar.edge = saved[0]
	DrivableCar.roads = saved[1]
	Player.edge = saved[2]
	t.root.remove_child(city)
	await t.process_frame
	t._finished.append(GROUP)

static func _water(t: SceneTree, b) -> void:
	t._check(not Waterfront.is_wet(WorldData.place("start").xz), "dry land")
	t._check(PlaceCatalog.ids().all(func(id): return not Waterfront.is_wet(WorldData.place(id).xz)), "no place is in the river")
	t._check(Waterfront.is_wet(b.to_local_xz(40.7120, -73.9700)) and Waterfront.is_wet(Vector2(100, 1300)), "the river is wet")
	t._check(not Waterfront.is_wet(Vector2(900, -300)) and not Waterfront.is_wet(Vector2(-900, 300)), "past the land edges is no river")
	var bad := []
	for x in range(-1000, 1500, 60):
		for y in range(-20, 1500, 60):
			var p := Vector2(x, y)
			if Waterfront.is_wet(p):
				var q := Waterfront.dry_spot(p)
				if not Outline.contains(q, -1.5) or Waterfront.past_railing(q) or b.in_building(q):
					bad.append(p)
	t._check(bad.is_empty(), "from anywhere in it there is a dry spot on the promenade (not from %s)" % [bad.slice(0, 3)])

## Metres along the drivable FDR from each way across it to the next.
static func gaps_along_fdr(crossings: Array[Vector2]) -> Array:
	var line := PackedVector2Array(Data.MEDIAN)
	line.reverse()
	var at := []
	for c in crossings:
		at.append(Waterfront._along(Array(line), c))
	var out := []
	for i in at.size() - 1:
		out.append(at[i + 1] - at[i])
	# The last lies on past the end of the drivable part, under the viaduct.
	out.append(StreetTrim.length_of(line) - at[-2] + line[-1].distance_to(crossings[-1]))
	return out

## Whether there is a way on foot from a to b in 4 m steps, going round buildings and never
## onto the FDR or its ramps: only over it, by the footbridges.
static func path_on_foot(a: Vector2, b: Vector2, builder, bridges := true) -> bool:
	const STEP := 4.0
	var box := Rect2(560, 40, 560, 900)  # south of Houston St's end, so not round by there
	var goal := Vector2i((b / STEP).round())
	var from := Vector2i((a / STEP).round())  # or the nearest open ground, if that is in a building
	for r in 12:
		var near := range(-r, r + 1).filter(func(k): return not builder.in_building(Vector2(from.x + k, from.y) * STEP))
		if not near.is_empty():
			from.x += near[0]
			break
	var seen := {from: true}
	var todo: Array = seen.keys()
	while not todo.is_empty():
		var c: Vector2i = todo.pop_back()
		if (c - goal).length() <= 1.5:
			return true
		var next := [c + Vector2i.LEFT, c + Vector2i.RIGHT, c + Vector2i.UP, c + Vector2i.DOWN]
		for line in Data.FOOTBRIDGES if bridges else []:
			for ends in [[line[0], line[3]], [line[3], line[0]]]:
				if (Vector2(c) * STEP).distance_to(ends[0]) < STEP * 1.5:
					next.append(Vector2i((ends[1] / STEP).round()))
		for n in next:
			var p := Vector2(n) * STEP
			if seen.has(n) or not box.has_point(p) or not Outline.contains(p) or builder.no_foot.on_road(p, 0.5) or builder.in_building(p):
				continue
			seen[n] = true
			todo.append(n)
	return false

static func _crossings(t: SceneTree, b, places) -> void:
	var gaps := gaps_along_fdr(Waterfront.CROSSINGS)
	t._check(gaps.max() <= 400.0 and gaps.min() > 0.0, "a way across at least every 400 m (%s)" % [gaps.map(func(g): return roundi(g))])
	var from: Vector2 = b.to_local_xz(40.7150, -73.9790)
	var middle := Waterfront.dry_spot(Vector2(1060, 500))
	t._check(path_on_foot(from, middle, b), "you can walk to the river")
	t._check(not path_on_foot(from, middle, b, false), "but only over the footbridges")
	var space: PhysicsDirectSpaceState3D = places.world.direct_space_state
	for line in Data.FOOTBRIDGES:
		for end in [line[0], line[3]]:
			var on: Vector2 = end + (end - (line[1] if end == line[0] else line[2])).normalized() * 1.5
			t._check(places.is_open(on) and not b.roads.on_road(on, 0.0) and Outline.contains(on), "the ramp at %s starts on open pavement" % end.round())
		# All the way over there is something to stand on, and headroom.
		var holes := []
		var length := StreetTrim.length_of(PackedVector2Array(line))
		var high := 0.0
		for k in 60:
			var p := Waterfront._point(line, length * (k + 0.5) / 60.0)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, 60, p.y), Vector3(p.x, -1, p.y), 1 | Waterfront.OVERHEAD))
			if hit.is_empty() or hit.position.y < 0.05 or absf(hit.position.y - high) > 0.6 or hit.position.y > Data.FOOTBRIDGE_TOP + 0.1:
				holes.append(p.round())
			high = hit.position.y if not hit.is_empty() else 0.0
		t._check(holes.is_empty(), "the footbridge at %s has no gap or step (%s)" % [line[1].round(), holes.slice(0, 3)])
		var mid: Vector2 = (line[1] + line[2]) * 0.5
		t._check(places.is_open(mid), "and cars go under it")

static func fdr_leads_onto(street: String, data: Dictionary, b) -> bool:
	var route := DriveRoute.between(b.traffic_paths, HOUSTON, Vector2(-900, 1100))
	var drives: Array = b.traffic_paths.filter(func(tp): return tp.fast)
	var on_drive := 0.0
	for i in route.size() - 1:
		var mid := (route[i] + route[i + 1]) * 0.5
		if drives.any(func(tp): return _off(mid, tp.pts) < 6.0):
			on_drive += route[i].distance_to(route[i + 1])
	var named := []
	for el in data.elements:
		if el.tags.get("name") == street and el.tags.has("highway"):
			named.append(b._way_points(el.geometry))
	return on_drive > 700.0 and named.any(func(pts): return _off(route[-1], pts) < 12.0)

static func _off(p: Vector2, line: PackedVector2Array) -> float:
	var best := INF
	for i in line.size() - 1:
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, line[i], line[i + 1])))
	return best

static func _drive(t: SceneTree, data: Dictionary, b) -> void:
	t._check(CityBuilder.ROAD_WIDTHS.motorway == 11.0 and CityBuilder.ROAD_WIDTHS.motorway_link == 6.0 and CityBuilder.ROAD_WIDTHS.trunk == 14.0
		and CityBuilder.ROAD_WIDTHS.primary_link == 8.0 and CityBuilder.ROAD_WIDTHS.secondary_link == 8.0, "the FDR and the ramps have their widths")
	t._check(b.traffic_paths.all(func(tp): return tp.oneway is bool and tp.fast is bool and tp.foot is bool), "every path says how it is driven")
	t._check(b.traffic_paths.any(func(tp): return tp.fast) and b.traffic_paths.all(func(tp): return not tp.fast or (tp.oneway and not tp.foot)), "the FDR is fast, one way each side, and nobody walks along it")
	var points := {}
	for tp in b.traffic_paths:
		for p in tp.pts:
			points[Vector2i(p.round())] = true
	var on := []
	var up := 0
	for el in data.elements:
		if CityBuilder.ROAD_WIDTHS.has(el.tags.get("highway")) and CityBuilder.ROAD_WIDTHS[el.tags.highway] >= 6.0 and (StreetTrim.is_bridge(el.tags) or el.id == FAR_STUB):
			up += 1
			for p in b._way_points(el.geometry).slice(1, -1) if el.id != FAR_STUB else [Vector2(-640, 462)]:
				if points.has(Vector2i(p.round())):
					on.append(el.id)
	t._check(up > 20 and on.is_empty(), "bridges and the viaduct carry no traffic (%d ways, %s)" % [up, on.slice(0, 3)])
	t._check(b.traffic_paths.all(func(tp): return _off(Vector2(-640, 462), tp.pts) > 12.0), "nor does what led only to the Manhattan Bridge")
	t._check(fdr_leads_onto("South Street", data, b), "the drivable FDR joins South St")
	var back := DriveRoute.between(b.traffic_paths, Vector2(300, 915), Vector2(1046, 100))
	t._check(not back.is_empty() and back.size() > 10, "and you can get on it from there and go back north")

## The one-way streets are a loop you can always get on along.
static func _traffic(t: SceneTree, b) -> void:
	var car: Node = TrafficCar.new()
	t.root.add_child(car)
	car.set_physics_process(false)
	car.network = b.traffic_paths
	seed(7)
	var wrong := []
	var fast := 0
	for i in b.traffic_paths.size():
		var tp: Dictionary = b.traffic_paths[i]
		if not tp.oneway:
			continue
		fast += 1
		car.start(tp.pts, tp.w * 0.5, tp.pts.size() - 2, -1)
		for k in 30:
			if car.street.get("oneway", false) and car._dir != 1:
				wrong.append(car.path[0])
			var opts: Array = car._corner_options(car.path[-1] if car._dir == 1 else car.path[0], ((car.path[-1] - car.path[-2]) if car._dir == 1 else (car.path[0] - car.path[1])).normalized())
			if opts.is_empty() and car.street.get("oneway", false):
				wrong.append(car.path[-1])
			car._next_street()
	t._check(fast > 15 and wrong.is_empty(), "a car on a one-way street always goes its way and has one to go on to (%d streets, not at %s)" % [fast, wrong.slice(0, 3)])
	for i in 80:
		car.respawn_away(Vector2(900, 500))
		if car.street.oneway and car._dir != 1:
			wrong.append(car.path[0])
	t._check(wrong.is_empty(), "nor does one come back the wrong way round")
	var drive: Dictionary = b.traffic_paths.filter(func(tp): return tp.fast)[0]
	car.start(drive.pts, 5.5, 0, 1)
	t._check(car.speed_on(car.street) == 16.0 and car.speed_on({}) == TrafficCar.CRUISE, "traffic does 16 m/s on the FDR and no more elsewhere")
	t._check(TrafficCar.look_ahead(16.0) > 16.0 * 16.0 / 28.0 + TrafficCar.LENGTH and TrafficCar.look_ahead(TrafficCar.CRUISE) == TrafficCar.LOOKAHEAD, "and looks far enough ahead to stop, without changing how it does in the streets")
	car.free()
	var cop: Node = PatrolCar.new()
	t.root.add_child(cop)
	cop.set_physics_process(false)
	cop.network = b.traffic_paths
	cop.global_position = Vector3(drive.pts[1].x, 0.08, drive.pts[1].y)
	cop.rotation.y = atan2(drive.pts[0].x - drive.pts[1].x, drive.pts[0].y - drive.pts[1].y)
	cop.snap_to_road()
	t._check(cop.street.get("fast", false) and cop._dir == 1, "a patrol car back on the FDR goes its way too")
	cop.free()

## Traffic left to itself on the FDR and South St for two and a half minutes: it gets on, keeps
## up its speed, gets off, and never stands about.
static func _flows(t: SceneTree, b) -> void:
	seed(11)
	var cars := []
	var fast: Array = b.traffic_paths.filter(func(tp): return tp.fast)
	for i in 12:
		var tp: Dictionary = fast[i % fast.size()]
		var car: Node3D = TrafficCar.new()
		car.network = b.traffic_paths
		t.root.add_child(car)
		car.set_physics_process(false)
		car.start(tp.pts, tp.w * 0.5, clampi(i / fast.size() * 6, 0, tp.pts.size() - 2), 1)
		cars.append(car)
	var stood := {}
	var worst := 0
	var top := 0.0
	var where := ""
	var changes := 0
	var was := cars.map(func(c): return c.street.fast)
	for step in 150 * 60:
		for i in cars.size():
			var car = cars[i]
			car._physics_process(1.0 / 60.0)
			top = maxf(top, car._speed)
			changes += 1 if car.street.fast != was[i] else 0
			was[i] = car.street.fast
			stood[car] = stood.get(car, 0) + 1 if car._speed < 0.3 else 0
			if stood[car] > worst:
				worst = stood[car]
				where = str(car.global_position.round())
	t._check(top > 15.0 and top <= 16.5, "traffic gets up to 16 m/s on the FDR (%.1f)" % top)
	t._check(changes >= 12, "and gets on and off it by itself (%d times)" % changes)
	# Over 24 other seeds the longest stop was 0.8 s.
	t._check(worst < 3 * 60, "nobody stands still for 3 s (%.1f s at most, at %s)" % [worst / 60.0, where])
	for car in cars:
		car.free()

## A police car after the player down the FDR at 20 m/s keeps up with them, its own way along
## the road; and when they are gone over to the other side it drives on, and leaves by a ramp.
static func _chased(t: SceneTree, b) -> void:
	seed(5)
	var way := DriveRoute.between(b.traffic_paths, HOUSTON, Vector2(620, 880))
	var target := Node3D.new()
	t.root.add_child(target)
	var cop: Node3D = PatrolCar.new()
	cop.network = b.traffic_paths
	t.root.add_child(cop)
	cop.set_physics_process(false)
	cop.global_position = Vector3(way[4].x, 0.08, way[4].y)
	var on := way[5] - way[4]
	cop.rotation.y = atan2(on.x, on.y)
	cop.snap_to_road()
	cop.pursuing = true
	cop.chase_target = target
	# Wanted, as in any chase: without that it turns at random at a fork, and the check hangs on luck.
	cop.player = target
	var state: Node = t.root.get_node("GameState")
	var heat: float = state.heat
	state.heat = 60.0
	var at := 0.0
	for i in 6:
		at += way[i].distance_to(way[i + 1])
	var length := StreetTrim.length_of(way)
	var furthest := 0.0
	var wrong := 0
	var steps := 0
	while at < length:
		var p := Waterfront._point(Array(way), at)
		target.global_position = Vector3(p.x, 0.1, p.y)
		cop._physics_process(1.0 / 60.0)
		wrong += 1 if not cop.direct and not TrafficCar.allows(cop.street, cop._dir) else 0
		at += 20.0 / 60.0
		steps += 1
		furthest = maxf(furthest, cop.global_position.distance_to(target.global_position))
	state.heat = heat
	var gap := cop.global_position.distance_to(target.global_position)
	t._check(steps > 25 * 60 and gap < 60.0, "a patrol car keeps up with a car down the FDR (%.0f m behind after %d s, %.0f at most)" % [gap, steps / 60, furthest])
	target.global_position = Vector3(850, 0.1, 640)
	var stood := 0
	var longest := 0
	var left := false
	for i in 60 * 60:
		cop.pursuing = i < 20 * 60
		cop._physics_process(1.0 / 60.0)
		wrong += 1 if not cop.direct and not TrafficCar.allows(cop.street, cop._dir) else 0
		stood = stood + 1 if cop._speed < 0.3 else 0
		longest = maxi(longest, stood)
		left = left or (not cop.direct and not cop.street.get("fast", false))
	t._check(left and longest < 20 * 60 and wrong == 0, "and when they get away it drives on and off the FDR (still %d s at most, %d steps the wrong way)" % [longest / 60, wrong])
	target.free()
	cop.free()

static func _closed(t: SceneTree, b, city: Node3D, places) -> void:
	var space: PhysicsDirectSpaceState3D = places.world.direct_space_state
	# Under the viaduct, wherever South St runs below it.
	var low := INF
	var under := 0
	var shut := []
	for s in b.street_samples:
		var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(s.p.x, 0.2, s.p.y), Vector3(s.p.x, 60, s.p.y), 1 | Waterfront.OVERHEAD))
		if up.is_empty():
			continue
		if up.collider.collision_layer == Waterfront.OVERHEAD:
			under += 1
			low = minf(low, up.position.y)
			if not places.is_open(s.p):
				shut.append(s.p.round())
	t._check(under > 10 and low >= 5.0, "at least 5 m of room under the viaduct and the bridges (%.2f m, over %d street points)" % [low, under])
	t._check(shut.is_empty(), "and the streets under them stay open (not %s)" % [shut.slice(0, 3)])
	# What is under the decks for looks (#128) hangs clear of everyone, and is only to be seen from near by.
	var bays := city.find_children("Bays_*", "MultiMeshInstance3D", true, false)
	var lowest := INF
	var most := 0
	for m: MultiMeshInstance3D in bays:
		most = maxi(most, m.multimesh.mesh.get_faces().size() / 3)
	for spec in Data.BRIDGES + [Data.VIADUCT]:
		var laid := {}
		Waterfront._lay_bays(laid, spec, spec.ramp[1] if not spec.ramp.is_empty() else 0.0, 1200.0)
		for tile in laid:
			for at: Transform3D in laid[tile][spec.id]:
				lowest = minf(lowest, (at * Waterfront._bay(spec).mesh(null).get_aabb()).position.y)
	t._check(bays.size() > 40 and lowest > 3.5, "beams run under every deck, over the roof of any truck (%.1f m at the lowest, by a ramp)" % lowest)
	t._check(most < 400 and bays.all(func(m): return m.visibility_range_end > 0.0), "and cost little (%d triangles a bay)" % most)
	var steel: ShaderMaterial = bays[0].multimesh.mesh.surface_get_material(0)
	t._check(steel in b.street_materials and steel.get_shader_parameter("graffiti_tex") != null, "the rain wets them, and the lamps light them")
	# A barrier across each approach: nothing gets up, at bonnet height or over a jump.
	for spec in Data.BRIDGES + [Data.VIADUCT]:
		if spec.closed < 0.0:
			continue
		var p := Waterfront._point(spec.line, spec.closed)
		var fwd := (Waterfront._point(spec.line, spec.closed + 1.0) - p).normalized()
		var gaps := []
		for k in range(-int(spec.width * 0.5) + 1, int(spec.width * 0.5)):
			var q: Vector2 = p + fwd.orthogonal() * k
			for y in [0.5, 1.6, 2.4]:
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x - fwd.x * 6.0, y, q.y - fwd.y * 6.0), Vector3(q.x + fwd.x * 3.0, y, q.y + fwd.y * 3.0), 1)).is_empty():
					gaps.append(k)
		t._check(gaps.is_empty(), "%s's approach is closed all across (%s)" % [spec.id, gaps.slice(0, 3)])
	# Delancey St goes on to the barrier, and Ridge St across in front of it.
	t._check(b.roads.on_road(Vector2(205, 160), 0.0) and places.is_open(Vector2(232, 171)) and places.is_open(Vector2(265, 198)), "Delancey St is open up to it")
	# Every solid thing keeps off the roads and the places.
	var bad := []
	var solid := func(p: Vector2) -> bool:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(p.x, 150, p.y), Vector3(p.x, -1, p.y), 1))
		return not hit.is_empty() and str(hit.collider.name).begins_with("Structures")
	for id in PlaceCatalog.ids():
		var xz: Vector2 = WorldData.place(id).xz
		if solid.call(xz):
			bad.append(id)
	for g in WorldData.tag_gates():
		if solid.call(g.stand):
			bad.append(g.stand)
	t._check(bad.is_empty(), "no place or tag gate is inside a barrier or a pier (%s)" % [bad])
	var hit_roads := []
	for tp in b.traffic_paths:
		var pts: PackedVector2Array = tp.pts
		var lane := TrafficCar.lane_of(tp.w * 0.5)
		for i in pts.size() - 1:
			var n := maxi(1, int(pts[i].distance_to(pts[i + 1]) / 3.0))
			var side := (pts[i + 1] - pts[i]).normalized().orthogonal()
			for k in n:
				var p: Vector2 = pts[i].lerp(pts[i + 1], (k + 0.5) / n)
				for off in [-lane - 0.95, -lane + 0.95] + ([] if tp.oneway else [lane - 0.95, lane + 0.95]):
					if solid.call(p + side * off):
						hit_roads.append(p.round())
	t._check(hit_roads.is_empty(), "nor is any traffic lane (%d points, %s)" % [hit_roads.size(), hit_roads.slice(0, 5)])
	t._check(city.get_node("Water").visible and city.get_node("FarShore").visible, "there is a river, and a far side to it")

static func _people(t: SceneTree, b, places) -> void:
	t._check(b.foot_paths.all(func(tp): return tp.foot) and b.foot_paths.size() > 400, "walkers keep to the streets people walk along")
	var on: Callable = func(p: Vector2) -> bool: return b.no_foot.on_road(p, 0.0)
	t._check(not b.street_samples.any(func(s): return on.call(s.p) and s.w < 9.0), "no street sample is the FDR's")
	var bad := []
	var walks := 0
	for tp in b.foot_paths:
		var riverside: bool = tp.w == 0.0
		walks += 1 if riverside else 0
		for i in tp.pts.size() - 1:
			for side in [1.0, -1.0]:
				var p := Pedestrian.sidewalk_point(tp.pts[i], tp.pts[i + 1], 0.0, tp.w * 0.5, side)
				if riverside and (not places.walkable(p) or Waterfront.past_railing(p)):
					bad.append(p.round())
	t._check(b.promenade.reduce(func(sum, line): return sum + StreetTrim.length_of(line), 0.0) > 1800.0 and bad.is_empty(), "the promenade can be walked, clear of the railing (%d stretches, %s)" % [walks, bad.slice(0, 3)])
	t._check(not places.walkable(Vector2(877, 523)), "nobody walks on the FDR")
	var birds: Array = Pigeons.spots_along(b.promenade)
	t._check(birds.size() > 40 and birds.all(func(s): return not on.call(s.p) and Outline.contains(s.p)), "there are pigeons by the river, none on the FDR (%d spots)" % birds.size())
	var lamps := StreetLights.promenade_spots(b.promenade)
	t._check(lamps.size() > 20 and lamps.all(func(l): return not b.roads.on_road(l.p, 0.0) and Outline.contains(l.p, -0.6)), "and lamps along the promenade (%d)" % lamps.size())
	var segs: Array = Courier.walkable_segs(b.roads.segs, func(_p): return true)
	t._check(segs.size() < b.roads.segs.size() and segs.all(func(s): return s.size() < 4 or s[3]), "a job's walk doesn't go along the FDR")

## Runs saved where the ground has changed.
static func _saves(t: SceneTree, b, places) -> void:
	var main: Node = load("res://scripts/main.gd").new()
	main._places = places
	main._builder = b
	var was := {"on the Williamsburg Bridge's closed approach": Vector2(300, 212), "in the river": Vector2(1000, 760), "under the railing": Outline.SHORE[2].lerp(Outline.SHORE[3], 0.5),
		"on the FDR": Vector2(877, 523), "on a footbridge's ramp": Data.FOOTBRIDGES[1][0].lerp(Data.FOOTBRIDGES[1][1], 0.7)}
	for where in was:
		var at = main.standing_spot(was[where])
		t._check(at != null and main.can_stand_at(at) and at.distance_to(was[where]) < 90.0 and at.distance_to(was[where]) > 0.3 and not b.no_foot.on_road(at, 0.0) and not Waterfront.is_wet(at),
			"a run saved %s goes on from the nearest open pavement (%s to %s)" % [where, was[where].round(), at])
	var by := Waterfront.dry_spot(Vector2(1060, 500))
	t._check(main.standing_spot(by) == by, "one saved on the promenade stays there")
	main.free()

## Whoever chases someone up a footbridge goes to the foot of it, up, and along.
static func _way_up(t: SceneTree) -> void:
	var line: Array = Data.FOOTBRIDGES[1]
	var mid: Vector2 = (line[1] + line[2]) * 0.5
	var up := Vector3(mid.x, Data.FOOTBRIDGE_TOP, mid.y)
	var here := Vector3(line[0].x - 20.0, 0.0, line[0].y)
	t._check(Waterfront.way_to(here, up) == Vector3(line[0].x, 0, line[0].y), "to the near end first")
	t._check(Waterfront.way_to(Vector3(line[0].x, 0.0, line[0].y), up).y > 5.0, "then up")
	t._check(Waterfront.way_to(Vector3(line[1].x, Data.FOOTBRIDGE_TOP, line[1].y), up) == up, "then to them")
	t._check(Waterfront.way_to(up, Vector3(line[3].x + 30.0, 0, line[3].y)) == Vector3(line[3].x, 0, line[3].y), "and down again after them")
	t._check(Waterfront.way_to(here, here + Vector3(9, 0, 0)) == here + Vector3(9, 0, 0), "on the ground, straight there")

## A player or a car put in the water is back on the promenade within a second, no worse off.
static func _swims(t: SceneTree, b, city: Node3D) -> void:
	var gs: Node = t.root.get_node("GameState")
	var keep: int = gs.cash
	gs.cash = 321
	var player: CharacterBody3D = Player.new()
	city.add_child(player)
	player.health.hp = 77.0
	for at in [Vector2(1100, 500), Vector2(200, 1200), Vector2(-500, 1150)]:
		player.global_position = Vector3(at.x, -1.0, at.y)
		for i in 60:
			await t.physics_frame
		var p := Vector2(player.global_position.x, player.global_position.z)
		t._check(not Waterfront.is_wet(p) and not Waterfront.past_railing(p) and absf(player.global_position.y) < 0.4 and not b.in_building(p),
			"in the water at %s, the player is back on the promenade at %s" % [at, player.global_position])
	t._check(gs.cash == 321 and player.health.hp >= 77.0, "with their cash and health")
	var car: Node3D = DrivableCar.new()
	car.transform = Transform3D(Basis(), Vector3(1100, 0.1, 450))
	city.add_child(car)
	car.health = 60.0
	player.enter_car(car)
	for i in 60:
		await t.physics_frame
	var c := Vector2(car.global_position.x, car.global_position.z)
	t._check(not Waterfront.is_wet(c) and Outline.contains(c, -1.5) and car.health == 60.0 and player.vehicle == car and gs.cash == 321, "so is a car, and whoever is in it (%s)" % c)
	player.toggle_car()
	await t.physics_frame
	t._check(not player.in_vehicle() and not Waterfront.is_wet(Vector2(player.global_position.x, player.global_position.z)), "and they can get out of it there")
	player.free()
	car.free()
	gs.cash = keep

## Points of the railing's line, `step` metres apart, each with the way out over the water.
static func _along_shore(step: float) -> Array:
	var out := []
	for i in Outline.SHORE.size() - 1:
		var a := Outline.SHORE[i]
		var b := Outline.SHORE[i + 1]
		var n := maxi(1, int(a.distance_to(b) / step))
		for k in n:
			out.append([a.lerp(b, (k + 0.5) / n), (b - a).normalized().orthogonal()])
	return out

## No road or path is drawn over the water, or over the promenade, and nobody drives or walks
## out there; so the promenade runs on past the piers.
static func _shoreline(t: SceneTree, b, city: Node3D) -> void:
	var over := {}
	var on_boards := {}
	for tile in b.tiles:
		var mi = b.tiles[tile].get_node_or_null("Roads")
		if mi == null:
			continue
		var a: Array = mi.mesh.surface_get_arrays(0)
		var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var c: PackedColorArray = a[Mesh.ARRAY_COLOR]
		for i in range(0, v.size(), 3):
			var mid := (v[i] + v[i + 1] + v[i + 2]) / 3.0
			for q: Vector3 in [v[i], v[i + 1], v[i + 2], mid]:
				var p := Vector2(q.x, q.z)
				var d := Waterfront.nearest_shore(p).distance_to(p)
				if d > 60.0:
					break
				if Waterfront.is_wet(p) and d > 0.05:
					over[p.round()] = true
				elif d < Waterfront.WALK_IN + Waterfront.WALK_WIDE * 0.5 - 0.1 and c[i].r < 0.45 and c[i].b > 0.3:
					on_boards[p.round()] = true
	for s in _along_shore(4.0):  # the roadway is one sheet for the whole city (world/ground.gd)
		if Waterfront.is_wet(s[0] + s[1] * 2.5) and _asphalt(b, s[0] + s[1] * 2.5):
			over[(s[0] + s[1] * 2.5).round()] = true
		if _asphalt(b, s[0] - s[1] * (Waterfront.WALK_IN + 0.5)):
			on_boards[s[0].round()] = true
	t._check(over.is_empty(), "no road or path is drawn over the river (%d points, %s)" % [over.size(), over.keys().slice(0, 4)])
	t._check(on_boards.is_empty(), "nor any asphalt over the promenade (%d points, %s)" % [on_boards.size(), on_boards.keys().slice(0, 4)])
	var out := []
	for tp in b.traffic_paths + b.foot_paths:
		for p in tp.pts:
			if Waterfront.is_wet(p):
				out.append(p.round())
	for s in b.roads.segs:
		for p in [s[0], s[1]]:
			if Waterfront.is_wet(p) and Waterfront.nearest_shore(p).distance_to(p) > 0.05:
				out.append(p.round())
	t._check(out.is_empty(), "and no street, traffic or walker goes out there (%s)" % [out.slice(0, 4)])
	var gap := 0.0
	var where := Vector2.ZERO
	for s in _along_shore(10.0):
		var best := INF
		for line in b.promenade:
			for p in line:
				best = minf(best, p.distance_to(s[0]))
		if best > gap:
			gap = best
			where = s[0]
	t._check(gap < 30.0, "the promenade follows the whole shore (at most %.0f m to it, at %s)" % [gap, where.round()])

## The surfaces of the streets meet cleanly: bends have no corners sticking out, and where the
## FDR or a ramp goes on from a wider road, the edge narrows by degrees.
static func _joins(t: SceneTree, b) -> void:
	var bad := 0
	for deg in range(-95, 96, 10):
		for hw in [3.0, 8.0]:
			var a := Vector2(-20, 0)
			var c := Vector2.RIGHT.rotated(deg_to_rad(deg)) * 20.0
			for p in CityBuilder.bend(a, Vector2.ZERO, c, hw):
				for d in [Vector2.RIGHT, c.normalized()]:
					bad += 1 if absf(p.dot(d.orthogonal())) > hw + 0.01 else 0
			var c2 := CityBuilder.bend(a, Vector2.ZERO, c, hw)
			for i in range(1, c2.size() - 1):  # lit as the strips are: the same way round
				bad += 1 if (c2[i] - c2[0]).cross(c2[i + 1] - c2[0]) > 0.001 else 0
	t._check(bad == 0, "no bend of a street sticks out past its edges (%d corners)" % bad)
	var blunt := []
	# [where the wide road ends, a point on the ramp, metres the wide road is across]
	for j in [[Vector2(218.8, 941.5), Vector2(228.8, 943.0), 16.0], [Vector2(412, 898), Vector2(424, 897), 14.0], [Vector2(1006, 137), Vector2(1004, 149), 16.0],
			[Vector2(814, 656), Vector2(812, 668), 16.0], [Vector2(486, 912), Vector2(474, 913), 11.0]]:
		var f: Vector2 = (j[1] - j[0]).normalized()
		for side in [1.0, -1.0]:
			if not _asphalt(b, j[0] + f * 2.0 + f.orthogonal() * side * (j[2] * 0.5 - 1.8)):
				blunt.append(j[0])
	t._check(blunt.is_empty(), "a ramp leaves a wider road without a step in the edge (not at %s)" % [blunt])

	# South of the viaduct's foot, where the ramp leaves the FDR beside it: the edge, metre by metre.
	var step := 0.0
	var last := -1.0
	var line := PackedVector2Array([Vector2(496, 910.7), Vector2(486, 912), Vector2(466, 913.7)])
	for k in 56:
		var p := StreetTrim._slice(line, 0.0, 1.0 + k * 0.5)[-1]
		var south := 0.0
		while south < 9.0 and _asphalt(b, p + Vector2(0, south)):
			south += 0.25
		if last >= 0.0:
			step = maxf(step, absf(south - last))
		last = south
	t._check(step <= 0.75, "nor where the ramp leaves the FDR at the viaduct's foot (a step of %.2f m)" % step)

## Whether asphalt is drawn at p.
static func _asphalt(b, p: Vector2) -> bool:
	return b.ground.to_curb(p) > 0.0

## Whatever is in the way, a swimmer or a car stands again close to where they went in, on
## ground that is free.
static func _rescues(t: SceneTree, b, city: Node3D) -> void:
	var player: CharacterBody3D = Player.new()
	city.add_child(player)
	player.set_physics_process(false)
	var car: Node3D = DrivableCar.new()
	city.add_child(car)
	car.set_physics_process(false)
	car.global_position = Vector3(0, 60, 0)
	player.global_position = Vector3(20, 60, 0)
	await t.physics_frame
	var places := Placement.new(city.get_world_3d(), b.roads, b.street_samples)
	var most := {"player": 0.0, "car": 0.0}
	var bad := []
	for s in _along_shore(6.0):
		var p: Vector2 = s[0] + s[1] * 1.5
		if not Waterfront.is_wet(p):
			continue
		for who in most:
			var body: Node3D = player if who == "player" else car
			body.global_position = Vector3(p.x, 0.2, p.y)
			if who == "player":
				player._stay_in()
			else:
				car._after_move(1.0 / 60.0)
			var at := Vector2(body.global_position.x, body.global_position.z)
			body.global_position = Vector3(0, 60, 0)
			most[who] = maxf(most[who], at.distance_to(p))
			if Waterfront.past_railing(at) or not Outline.contains(at, -1.0) or not places.is_open(at, true) or b.in_building(at) or b.no_foot.on_road(at, 0.0):
				bad.append([who, at.round()])
	print("RESCUE at most %.1f m for the player, %.1f m for a car" % [most.player, most.car])
	t._check(most.player < 8.0 and most.car < 15.0, "along the whole shore the way back is short (player %.1f m, car %.1f m at most)" % [most.player, most.car])
	t._check(bad.is_empty(), "and ends on open ground behind the railing (%s)" % [bad.slice(0, 4)])

	# Something stands there already: a car, a parked car, a person.
	var on: Array = _along_shore(6.0)[40]
	var wet: Vector2 = on[0] + on[1] * 1.5
	for layer in [1, DrivableCar.PARKED_LAYER, 2]:
		for who in most:
			var body: Node3D = player if who == "player" else car
			var go := func() -> Vector2:
				body.global_position = Vector3(wet.x, 0.2, wet.y)
				if who == "player":
					player._stay_in()
				else:
					car._after_move(1.0 / 60.0)
				var at := Vector2(body.global_position.x, body.global_position.z)
				body.global_position = Vector3(0, 60, 0)
				return at
			var first: Vector2 = go.call()
			var block := StaticBody3D.new()
			var cs := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(2.0, 1.6, 4.4) if layer != 2 else Vector3(0.7, 1.8, 0.7)
			cs.shape = box
			block.add_child(cs)
			block.collision_layer = layer
			city.add_child(block)
			block.global_position = Vector3(first.x, 0.9, first.y)
			await t.physics_frame
			await t.physics_frame
			var second: Vector2 = go.call()
			var apart := second.distance_to(first)
			t._check(apart > (0.6 if layer == 2 else 1.2) and second.distance_to(wet) < 20.0 and not Waterfront.past_railing(second),
				"the %s isn't put down on something on layer %d (%.1f m beside it)" % [who, layer, apart])
			block.free()
			await t.physics_frame

	# With the whole promenade there taken, still back on land, at the nearest spot that is no building.
	var never := Waterfront.dry_spot(wet, places, func(_p, _along): return false)
	t._check(not Waterfront.past_railing(never) and never.distance_to(wet) < 8.0 and places.is_open(never), "with nothing free, land all the same (%s from %s)" % [never.round(), wet.round()])
	player.free()
	car.free()

## A car driven at a footbridge's ramp stays on the ground; there is room for people to go up.
static func _up_the_ramps(t: SceneTree, city: Node3D) -> void:
	var space := city.get_world_3d().direct_space_state
	for line in Data.FOOTBRIDGES:
		for ends in [[line[0], line[1]], [line[3], line[2]]]:
			var way: Vector2 = (ends[1] - ends[0]).normalized()
			for off in [0.0, 0.7]:
				var from: Vector2 = ends[0] - way * 7.0 + way.orthogonal() * off
				var car: Node3D = DrivableCar.new()
				car.transform = Transform3D(Basis(Vector3.UP, atan2(way.x, way.y)), Vector3(from.x, 0.1, from.y))
				city.add_child(car)
				car.set_physics_process(false)  # it is driven from here
				var high := 0.0
				for i in 150:
					if i > 2:
						car.drive_input(1.0, 0.0, false, 1.0 / 60.0)
					await t.physics_frame
					high = maxf(high, car.global_position.y)
				t._check(high < 1.0, "a car doesn't get up the ramp at %s (%.1f m up, then at %.1f)" % [ends[0].round(), high, car.global_position.y])
				car.free()
			var shut := 0
			var body := CapsuleShape3D.new()
			body.radius = 0.35
			body.height = 1.7
			for k in 24:
				var p: Vector2 = ends[0] + way * (k * 0.25 - 1.0)
				var q := PhysicsShapeQueryParameters3D.new()
				q.shape = body
				q.transform = Transform3D(Basis(), Vector3(p.x, maxf(0.0, k * 0.25 - 1.0) * 0.27 + 1.15, p.y))
				q.collision_mask = 1 | Waterfront.LOW_WALL
				shut += 0 if space.intersect_shape(q, 1).is_empty() else 1
			t._check(shut == 0, "but someone on foot walks straight on to it (%d of 24 steps blocked)" % shut)
			# And from any side, heading where a cop after someone up there heads.
			var up := Vector3(ends[1].x, Data.FOOTBRIDGE_TOP, ends[1].y)
			var them := []
			for k in 9:
				var who := CharacterBody3D.new()
				var cs := CollisionShape3D.new()
				cs.shape = body
				cs.position.y = 0.85
				who.add_child(cs)
				who.collision_layer = 0
				who.collision_mask = 1 | Waterfront.OVERHEAD
				var p: Vector2 = ends[0] - way.rotated((k - 4) * 0.3) * 2.6
				who.position = Vector3(p.x, 0.1, p.y)
				city.add_child(who)
				them.append(who)
			for i in 420:
				await t.physics_frame
				for who in them:
					var to: Vector3 = Waterfront.way_to(who.global_position, up) - who.global_position
					var go := Vector2(to.x, to.z).limit_length(1.0) * 5.0
					who.velocity = Vector3(go.x, who.velocity.y - 0.3 if not who.is_on_floor() else -0.5, go.y)
					who.move_and_slide()
			var left := them.filter(func(who): return who.global_position.y < Waterfront.CLIMB)
			t._check(left.is_empty(), "and nobody gets caught at the foot (%d of 9)" % left.size())
			for who in them:
				who.free()

## Getting out with the car hard up against the railing, any way round.
static func _by_the_railing(t: SceneTree, city: Node3D) -> void:
	var on := Outline.SHORE[2].lerp(Outline.SHORE[3], 0.4)
	var out := (Outline.SHORE[3] - Outline.SHORE[2]).normalized().orthogonal()
	for turn in 8:
		var facing := out.rotated(TAU * turn / 8.0)
		var start := on - out * 9.0
		var car: Node3D = DrivableCar.new()
		car.transform = Transform3D(Basis(Vector3.UP, atan2(facing.x, facing.y)), Vector3(start.x, 0.05, start.y))
		city.add_child(car)
		var player: CharacterBody3D = Player.new()
		city.add_child(player)
		await t.physics_frame
		player.enter_car(car)
		# Pushed sideways, whatever way it points, until the railing stops it.
		car.set_physics_process(false)
		for i in 60:
			car.move_and_collide(Vector3(out.x, 0, out.y) * 0.25)
		await t.physics_frame
		var at := Vector2(car.global_position.x, car.global_position.z)
		var gap := (on - at).dot(out)
		t._check(gap > 0.9 and gap < 4.0, "the railing holds a car facing %d eighths round (%.1f m from the line)" % [turn, gap])
		player.toggle_car()
		await t.physics_frame
		car.set_physics_process(true)
		for i in 20:
			await t.physics_frame
		var p := Vector2(player.global_position.x, player.global_position.z)
		t._check(not player.in_vehicle() and not Waterfront.is_wet(p) and (on - p).dot(out) > 0.8 and EnterExit.box_distance(car, player.global_position) >= 0.3,
			"and its driver gets out on this side of it (%.1f m from the line)" % (on - p).dot(out))
		player.free()
		car.free()

## A driver carjacked on the FDR gets out, runs off it the short way and on beside it, not along it.
static func _driver_runs(t: SceneTree, b, city: Node3D, places) -> void:
	var player := Node3D.new()
	city.add_child(player)
	var bad := []
	var ran := 0
	for tp in b.traffic_paths.filter(func(x): return x.fast):
		var car: Node3D = TrafficCar.new()
		car.network = b.traffic_paths
		car.open_check = places.walkable
		city.add_child(car)
		car.set_physics_process(false)
		car.start(tp.pts, tp.w * 0.5, tp.pts.size() / 2 - 1, 1)
		player.global_position = car.global_position + Vector3(2, 0, 0)
		var before := t.get_nodes_in_group("pedestrians")
		var taken: Node3D = EnterExit._spawn(car, car.model_copy())
		EnterExit._driver_flees(car, player, taken)
		for ped in t.get_nodes_in_group("pedestrians"):
			if ped in before:
				continue
			ran += 1
			t._check(ped._boarding != null and EnterExit.box_distance(taken, ped.global_position) == 0.0, "they start out in their seat")
			var off := 0  # steps on their line beside the road; the way there may cross a median
			for i in 720:
				ped._physics_process(1.0 / 60.0)
				var there := Vector2(ped.position.x, ped.position.z)
				if not ped._back and ped._boarding == null and not b.roads.on_road(there, 0.0):
					off += 1
				elif off > 0 or i == 719:
					bad.append([ped.position.round(), i, off])
					break
				if off > 90:
					break
			ped.free()
		taken.free()
		car.free()
	t._check(ran > 2 and bad.is_empty(), "a driver carjacked on the FDR runs along beside it (%d ran, on the road at %s)" % [ran, bad.slice(0, 3)])
	player.free()
	await t.physics_frame
