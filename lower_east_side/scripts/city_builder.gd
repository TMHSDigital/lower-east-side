extends RefCounted
## Turns OpenStreetMap ways into the grey-box city: building and street meshes,
## the ground, and rows of backdrop blocks behind the land edges. Also collects what
## gameplay needs from the map: street segments, street samples, storefront walls, corner
## sign spots and drivable paths. What counts as the map is world/outline.gd: ways wholly
## outside it are left out, and gameplay's streets end at its line.

## The M1 map's box: East Houston St south to past Grand St, Eldridge St east to Pitt St.
## Turf zones drawn live (main.gd) cover this and no more, as the baked ones do.
const M1_BBOX := {"south": 40.7155, "west": -73.9925, "north": 40.7225, "east": -73.9820}
## Where the player starts: the busy first blocks around Delancey, Rivington and
## Orchard (the first map's middle), not the middle of the bigger box.
const START_AT := {"lat": 40.7200, "lon": -73.98875}
## Map metres are measured from here: the middle of the M1 map. Fixed, whatever
## the map covers, because saves, the baked places and the zones (world/world_data.gd) all hold them.
const ORIGIN := {"lat": 40.7190, "lon": -73.98725}
const LEVEL_HEIGHT := 3.3
const M_PER_LAT := 110540.0

const ROAD_WIDTHS := {
	"primary": 16.0, "secondary": 14.0, "tertiary": 12.0, "residential": 10.0,
	"unclassified": 9.0, "service": 5.0, "living_street": 7.0,
	"pedestrian": 6.0, "footway": 2.5, "cycleway": 2.0, "path": 2.0,
}
const FACADE_COLORS := [
	Color(0.55, 0.30, 0.24), Color(0.62, 0.38, 0.29), Color(0.48, 0.27, 0.22),
	Color(0.70, 0.62, 0.52), Color(0.58, 0.56, 0.52), Color(0.42, 0.33, 0.28),
	Color(0.66, 0.47, 0.36),
]

const DRAW_PAST := 120.0  # metres streets are drawn on past the outline, to behind the backdrop
const GROUND_PAST := 250.0  # and the ground
const SCRAP := 60.0  # metres of joined-up street below which traffic doesn't use it

const RoadGrid := preload("res://scripts/road_grid.gd")
const Outline := preload("res://scripts/world/outline.gd")
const StreetTrim := preload("res://scripts/world/street_trim.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")

var stats := {"buildings": 0, "roads": 0, "skipped": 0}
var sign_spots: Array = []  # street ends, for corner signs
var shop_edges: Array = []  # [a, b, outward normal] for ground-floor walls
var roads := RoadGrid.new()  # every street surface
## [{p: Vector2, dir: Vector2, w: float, i: int}]. `i` counts every sample the map would have
## untrimmed: what alternates along a street goes by it, so a trimmed street elsewhere
## doesn't move the lamps on the rest.
var street_samples: Array = []
var traffic_paths: Array = []  # [{pts: PackedVector2Array, w: float}] for drivable streets
var spawn_candidates: Array[Vector2] = []  # points on wide streets, for the player start
var bmin := Vector2(INF, INF)  # extent of the mapped buildings
var bmax := Vector2(-INF, -INF)
var street_materials: Array[ShaderMaterial] = []  # streets and ground, for weather.gd's wetness

var _m_per_lon := 111320.0 * cos(deg_to_rad(ORIGIN.lat))
var _city: Node3D
var _draw_area := PackedVector2Array()  # the outline and DRAW_PAST
var _walls := {}  # the footprints, for looking up (street_trim.gd)

## The player's start area (START_AT) in map metres; places.gd's "start" is found near it.
func start_anchor() -> Vector2:
	return to_local_xz(START_AT.lat, START_AT.lon)

## The latitude (x) and longitude (y) of a point in map metres.
func to_lat_lon(p: Vector2) -> Vector2:
	return Vector2(ORIGIN.lat - p.y / M_PER_LAT, ORIGIN.lon + p.x / _m_per_lon)

## The M1 map's box in map metres.
func m1_box() -> Rect2:
	var nw := to_local_xz(M1_BBOX.north, M1_BBOX.west)
	return Rect2(nw, to_local_xz(M1_BBOX.south, M1_BBOX.east) - nw)

func to_local_xz(lat: float, lon: float) -> Vector2:
	# x = east, y here = z in 3D (south is +z, so north is "forward" -z).
	return Vector2((lon - ORIGIN.lon) * _m_per_lon, -(lat - ORIGIN.lat) * M_PER_LAT)

func build(data: Dictionary, city: Node3D) -> void:
	# data is parsed Overpass JSON; meshes and colliders are added under city.
	_city = city
	var bst := SurfaceTool.new()
	bst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rst := SurfaceTool.new()
	rst.begin(Mesh.PRIMITIVE_TRIANGLES)

	_draw_area = Outline.grown(DRAW_PAST)
	var footprints := []
	var streets := []
	for el in data.elements:
		if typeof(el) != TYPE_DICTIONARY or el.get("type") != "way" or not el.has("geometry"):
			continue
		var tags: Dictionary = el.tags if typeof(el.get("tags")) == TYPE_DICTIONARY else {}
		var pts := _way_points(el.geometry)
		if pts.is_empty():
			stats.skipped += 1  # malformed geometry (a downloaded or edited file): leave the way out
			continue
		if tags.has("building") and (String(tags.building) in ["roof", "canopy", "carport"] or StreetTrim.is_underground(tags)):
			continue
		if not (tags.has("building") or ROAD_WIDTHS.has(tags.get("highway"))) or not Outline.touches(pts):
			continue
		if tags.has("building"):
			if _add_building(bst, pts, tags, int(el.get("id", 0))):
				stats.buildings += 1
				footprints.append(pts)
				for q in pts:
					bmin = bmin.min(q)
					bmax = bmax.max(q)
			else:
				stats.skipped += 1
		elif StreetTrim.length_of(pts) > 0.1:
			streets.append({"pts": pts, "w": ROAD_WIDTHS[tags.highway], "tags": tags})
	_walls = StreetTrim.index_of(footprints)
	var count := 0
	for way in streets:
		count = _add_street(rst, way, count)
	traffic_paths = StreetTrim.drop_scraps(traffic_paths, SCRAP)

	roads.build()
	_add_backdrop(bst)
	_add_ground()
	_add_mesh(bst.commit(), Art.facade_material(), true, "Buildings")
	var street_mat := Art.street_material(true)
	street_materials.append(street_mat)
	_add_mesh(rst.commit(), street_mat, false, "Roads")

## Draws a street or path and takes what gameplay needs from it, without the stretches
## inside buildings (street_trim.gd). `count` is how many samples the streets before it
## had; returns that with its own.
func _add_street(rst: SurfaceTool, way: Dictionary, count: int) -> int:
	var w: float = way.w
	var bridge := not str(way.tags.get("bridge", "no")) in ["no", ""]
	# The bridges are still to be built (M2 Task 8). The foot of the Williamsburg Bridge was
	# drawn flat on the first map, and stays; the rest is left out.
	if StreetTrim.is_hidden(way.tags) or (bridge and not _in_m1(way.pts)):
		return count + (_samples_on(way).size() if w >= 9.0 else 0)
	# Only streets are trimmed: a path into a building is a doorstep, and nobody drives on it.
	var pieces := StreetTrim.trim_one(way, _walls) if w >= 5.0 else [way]
	var near_line := Outline.side(way.pts) != Outline.ALL_IN
	var drawn := false
	for piece in pieces:
		for bit in StreetTrim.clip(piece, _draw_area) if near_line else [piece]:
			drawn = true
			# Ground is y 0. Footways and streets sit well apart so they never z-fight.
			_add_road(rst, bit.pts, w, 0.08 if w >= 5.0 else 0.04, w >= 5.0, bit.get("from", 0.0))
			if w >= 5.0:
				for i in bit.pts.size() - 1:
					roads.segs.append([bit.pts[i], bit.pts[i + 1], w * 0.5])
	stats.roads += 1 if drawn else 0
	if w < 9.0:
		return count
	var kept := []
	for piece in pieces:
		kept.append_array(StreetTrim.clip(piece, Outline.POLY) if near_line else [piece])
	for s in _samples_on(way):
		if kept.any(func(k): return s.at >= k.from and s.at <= k.to) and not StreetTrim.inside(s.p, _walls):
			street_samples.append({"p": s.p, "dir": s.dir, "w": w, "i": count})
		count += 1
	for piece in kept:
		for p in piece.pts:
			spawn_candidates.append(p)
		if not bridge:
			for lane in StreetTrim.lanes(piece, _walls, TrafficCar.lane_of(w * 0.5)):
				traffic_paths.append({"pts": lane.pts, "w": w})
		if way.tags.has("name"):
			var last: int = piece.pts.size() - 1
			for e in [0, last]:
				if not piece.cut[0 if e == 0 else 1]:  # a cut end is no corner
					var nb := 1 if e == 0 else last - 1
					sign_spots.append({"name": String(way.tags.name), "p": piece.pts[e], "dir": (piece.pts[e] - piece.pts[nb]).normalized(), "w": w})
	return count

func _in_m1(pts: PackedVector2Array) -> bool:
	var box := m1_box()
	return Array(pts).any(func(p): return box.has_point(p))

## A street's samples, about every 15 m: {p, dir, at: metres along it}.
func _samples_on(way: Dictionary) -> Array:
	var out := []
	var pts: PackedVector2Array = way.pts
	var at := 0.0
	for i in pts.size() - 1:
		var seg_len := pts[i].distance_to(pts[i + 1])
		var n := int(seg_len / 15.0)
		for k in n:
			var t := (k + 0.5) / n
			out.append({"p": pts[i].lerp(pts[i + 1], t), "dir": (pts[i + 1] - pts[i]).normalized(), "at": at + seg_len * t})
		at += seg_len
	return out

## A way's points in local metres, or an empty array if any point lacks a numeric lat and lon.
func _way_points(geometry) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if typeof(geometry) != TYPE_ARRAY:
		return pts
	for g in geometry:
		if typeof(g) != TYPE_DICTIONARY or typeof(g.get("lat")) not in [TYPE_FLOAT, TYPE_INT] \
				or typeof(g.get("lon")) not in [TYPE_FLOAT, TYPE_INT]:
			return PackedVector2Array()
		pts.append(to_local_xz(g.lat, g.lon))
	return pts

func _building_height(tags: Dictionary, id: int) -> float:
	if tags.has("height"):
		var h := String(tags.height).to_float()
		if h > 0.0:
			return h
	if tags.has("building:levels"):
		var lv := String(tags["building:levels"]).to_float()
		if lv > 0.0:
			return lv * LEVEL_HEIGHT + 1.0
	# Typical LES tenement: 4 to 6 floors.
	var rng := RandomNumberGenerator.new()
	rng.seed = id
	return rng.randi_range(4, 6) * LEVEL_HEIGHT + 1.0

func _add_building(st: SurfaceTool, pts: PackedVector2Array, tags: Dictionary, id: int) -> bool:
	if pts.size() > 1 and pts[0].is_equal_approx(pts[pts.size() - 1]):
		pts.remove_at(pts.size() - 1)
	if pts.size() < 3:
		return false
	var h := _building_height(tags, id)
	var base := 0.0
	if tags.has("min_height"):
		base = String(tags.min_height).to_float()
	elif tags.has("building:min_level"):
		base = String(tags["building:min_level"]).to_float() * LEVEL_HEIGHT
	if base >= h:
		return false
	var rng := RandomNumberGenerator.new()
	rng.seed = id * 7 + 3
	var col: Color = FACADE_COLORS[rng.randi() % FACADE_COLORS.size()]
	col = col.lightened(rng.randf_range(-0.06, 0.06))

	# Walls. Orientation decides which way is "outside".
	var ccw := _signed_area(pts) > 0.0
	st.set_color(col)
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var edge := (b - a)
		if edge.length() < 0.01:
			continue
		var n2 := Vector2(edge.y, -edge.x).normalized()
		if ccw:
			n2 = -n2
		# Map projection can flip handedness, so test the normal against the outline itself.
		if Geometry2D.is_point_in_polygon((a + b) * 0.5 + n2 * 0.05, pts):
			n2 = -n2
		var n := Vector3(n2.x, 0, n2.y)
		if base < 0.5 and edge.length() >= 6.5:
			shop_edges.append([a, b, n2])
		var a0 := Vector3(a.x, base, a.y)
		var b0 := Vector3(b.x, base, b.y)
		var a1 := Vector3(a.x, h, a.y)
		var b1 := Vector3(b.x, h, b.y)
		for v in [a0, b0, b1, a0, b1, a1]:
			st.set_normal(n)
			st.add_vertex(v)

	# Roof.
	var tris := Geometry2D.triangulate_polygon(pts)
	if tris.is_empty():
		return true  # walls only for broken outlines
	st.set_color(col.darkened(0.35))
	for i in tris:
		st.set_normal(Vector3.UP)
		st.add_vertex(Vector3(pts[i].x, h, pts[i].y))
	return true

## Three rows of anonymous blocks just past the outline's land edges, so the city doesn't
## end in an empty plain; the river side stays open. A block is left out where it would
## stand in the outline or a real building, and, in the two nearer rows, on a street; the
## outer row closes off street views, like a far T-junction.
func _add_backdrop(st: SurfaceTool) -> void:
	var keep := shop_edges.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var id := 900000
	var n := 0
	for row in 3:
		var depth: float = [26.0, 30.0, 34.0][row]
		var ring := Outline.grown([8.0, 42.0, 80.0][row])
		ring.append(ring[0])
		var length := StreetTrim.length_of(ring)
		var t := 0.0
		var seg := 0
		var seg_at := 0.0  # metres round the ring to the start of seg
		var a := ring[0]
		while t < length:
			t = minf(t + rng.randf_range(16.0, 30.0), length)
			while seg < ring.size() - 2 and seg_at + ring[seg].distance_to(ring[seg + 1]) < t:
				seg_at += ring[seg].distance_to(ring[seg + 1])
				seg += 1
			var b := ring[seg].move_toward(ring[seg + 1], t - seg_at)
			var h := rng.randf_range(13.0, 24.0) + mini(row, 1) * rng.randf_range(4.0, 16.0) + (6.0 if row == 2 else 0.0)
			var quad := _backdrop_block(a, b, depth)
			a = b
			if quad.is_empty() or not _backdrop_fits(quad, row < 2):
				continue
			id += 1
			if _add_building(st, quad, {"height": str(h)}, id):
				n += 1
	shop_edges.resize(keep)  # no storefronts or signs out here
	print("BACKDROP blocks=%d" % n)

## The four corners of a block with its front from a to b, on the side away from the
## outline; empty if the front is too short, or faces the river.
func _backdrop_block(a: Vector2, b: Vector2, depth: float) -> PackedVector2Array:
	var mid := (a + b) * 0.5
	var back := (mid - Outline.nearest_inside(mid)).normalized()
	if a.distance_to(b) < 6.0 or Outline.on_shore(mid):
		return PackedVector2Array()
	var out := (b - a).orthogonal().normalized() * depth
	if out.dot(back) < 0.0:
		out = -out
	return PackedVector2Array([a, b, b + out, a + out])

func _backdrop_fits(quad: PackedVector2Array, off_streets: bool) -> bool:
	var box := StreetTrim.box_of(quad)
	for poly in [Outline.POLY] + StreetTrim.near(box, _walls):
		if not Geometry2D.intersect_polygons(quad, poly).is_empty():
			return false
	if not off_streets:
		return true
	for sg in roads.segs_in(box.grow(2.0)):
		if Geometry2D.is_point_in_polygon(sg[0], quad):
			return false
		for k in 4:
			var near := Geometry2D.get_closest_points_between_segments(sg[0], sg[1], quad[k], quad[(k + 1) % 4])
			if near[0].distance_to(near[1]) < sg[2] + 2.0:
				return false
	return true

func _signed_area(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5

func _add_road(st: SurfaceTool, pts: PackedVector2Array, width: float, y: float, is_street: bool, along := 0.0) -> void:
	var col := Color(0.38, 0.38, 0.39) if is_street else Color(0.5, 0.48, 0.46)
	st.set_color(col)
	var hw := width * 0.5
	# UV = (metres along, metres across from centre); UV2.x = half width, or -1 on joint caps
	# so the street shader draws lane markings only on the straight runs. `along` starts at how
	# far along its street this piece begins, so trimming doesn't shift the dashes.
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var d := (b - a)
		var seg := d.length()
		if seg < 0.01:
			continue
		var side := Vector2(-d.y, d.x).normalized() * hw
		var quad := [a + side, b + side, b - side, a - side]
		var uvs := [Vector2(along, hw), Vector2(along + seg, hw), Vector2(along + seg, -hw), Vector2(along, -hw)]
		for k in [0, 1, 2, 0, 2, 3]:
			st.set_normal(Vector3.UP)
			st.set_uv(uvs[k])
			st.set_uv2(Vector2(hw, 0))
			st.add_vertex(Vector3(quad[k].x, y, quad[k].y))
		along += seg
		# Square cap at each joint so corners don't show gaps.
		var f := d.normalized() * hw
		var cap := [b + side + f, b - side + f, b - side - f, b + side - f]
		if i < pts.size() - 2:
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3.UP)
				st.set_uv(Vector2.ZERO)
				st.set_uv2(Vector2(-1, 0))
				st.add_vertex(Vector3(cap[k].x, y + 0.002, cap[k].y))

func _add_ground() -> void:
	var area := Outline.bounds().grow(GROUND_PAST)
	var size := area.size
	var mid := Vector3(area.get_center().x, 0, area.get_center().y)
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	plane.material = Art.street_material(false)  # sidewalk concrete everywhere off-street
	street_materials.append(plane.material)
	mi.mesh = plane
	mi.name = "Ground"
	mi.position = mid
	_city.add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, 1, size.y)
	cs.shape = box
	cs.position = mid + Vector3(0, -0.5, 0)
	body.add_child(cs)
	_city.add_child(body)

func _add_mesh(mesh: ArrayMesh, mat: Material, collide: bool, node_name: String) -> void:
	if mesh == null or mesh.get_surface_count() == 0:
		return
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	_city.add_child(mi)
	if collide:
		mi.create_trimesh_collision()
