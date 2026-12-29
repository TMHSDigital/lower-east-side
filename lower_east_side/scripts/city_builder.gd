extends RefCounted
## Turns OpenStreetMap ways into the grey-box city: building and street meshes in tiles
## (world/tiles.gd), the ground, and rows of backdrop blocks behind the land edges. Also collects what
## gameplay needs from the map: street segments, street samples, storefront walls, corner
## sign spots and drivable paths. What counts as the map is world/outline.gd: ways wholly
## outside it are left out, and gameplay's streets end at its line.

## The M1 map's box: East Houston St south to past Grand St, Eldridge St east to Pitt St.
## Turf zones z00 to z23 were cut from this; the ground outside it has zones of its own.
const M1_BBOX := {"south": 40.7155, "west": -73.9925, "north": 40.7225, "east": -73.9820}
## Where the player starts: the busy first blocks around Delancey, Rivington and
## Orchard (the first map's middle), not the middle of the bigger box.
const START_AT := {"lat": 40.7200, "lon": -73.98875}
## Map metres are measured from here: the middle of the M1 map. Fixed, whatever
## the map covers, because saves, the baked places and the zones (world/world_data.gd) all hold them.
const ORIGIN := {"lat": 40.7190, "lon": -73.98725}
const LEVEL_HEIGHT := 3.3
## The sidewalk is drawn with soft edges, so among the see-through things: before all of them, or it
## would paint over the shadows and puddles that lie on it.
const UNDERFOOT := -10
const M_PER_LAT := 110540.0

const ROAD_WIDTHS := {
	"motorway": 11.0, "motorway_link": 6.0, "trunk": 14.0, "primary_link": 8.0, "secondary_link": 8.0,
	"primary": 16.0, "secondary": 14.0, "tertiary": 12.0, "residential": 10.0,
	"unclassified": 9.0, "service": 5.0, "living_street": 7.0,
	"pedestrian": 6.0, "footway": 2.5, "cycleway": 2.0, "path": 2.0,
}
## The roads that are driven one way only, in the order of their points (OpenStreetMap maps
## each side of the FDR Drive, and each ramp, as a way of its own).
const ONE_WAY := ["motorway", "motorway_link", "trunk", "primary_link", "secondary_link"]
const NO_FOOT := ["motorway", "motorway_link", "trunk"]  # nobody walks along these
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
const Fuller := preload("res://scripts/world/fuller.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const Tiles := preload("res://scripts/world/tiles.gd")
const Ground := preload("res://scripts/world/ground.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")

var stats := {"buildings": 0, "roads": 0, "skipped": 0, "road_length": 0.0, "path_length": 0.0}  # road_length: metres of street and path drawn
## Tile -> its Node3D, which holds its Buildings and Roads meshes and one static collider for
## the buildings. A building is in the tile its middle is in, whole; streets are cut at the edges.
var tiles := {}
var facade_material: ShaderMaterial  # every tile's buildings share it, for day_night.gd; null with none
var sign_spots: Array = []  # street ends, for corner signs
var shop_edges: Array = []  # [a, b, outward normal, the building's own number] for ground-floor walls
var front_walls: Array = []  # the same with the short ones, for world/doors.gd
var roads := RoadGrid.new()  # every street surface
## [{p: Vector2, dir: Vector2, w: float, i: int}]. `i` counts every sample the map would have
## untrimmed: what alternates along a street goes by it, so a trimmed street elsewhere
## doesn't move the lamps on the rest.
var street_samples: Array = []
var streets: Array = []  # what is laid as roadway: [{pts, w, fast, oneway}], for world/ground.gd
var ground  # world/ground.gd, once built
var escapes: Array = []  # where fire escapes could hang: [{p on the wall, n, w, floors}], for world/dressing.gd
var upper_walls: Array = []  # walls with windows over the ground floor: [{a, along, n, l, h, seed, house (world/fuller.gd)}]
var roof_things: Array = []  # [{kind (street_kit.gd), p: Vector3, turn, size}]
var full_roofs: Array = []  # those with a wall round them (world/fuller.gd): [{pts inside it, y, id, stood: [Vector3(x, y, meters round it)], house}]
var tanks: Array = []  # and water tanks stand: [{p: Vector3, turn, size}]
## The drivable streets: [{pts: PackedVector2Array, w: float, oneway: bool, fast: bool, foot: bool}].
## A oneway one is driven in the order of its points, traffic does TrafficCar.FAST on a fast
## one (the FDR Drive), and nobody walks beside one that isn't `foot`.
var traffic_paths: Array = []
## The streets people walk along, for the walkers: traffic_paths' `foot` ones, and what
## world/waterfront.gd adds along the river.
var foot_paths: Array = []
var promenade: Array = []  # clear stretches of the riverside walk, as lines (world/waterfront.gd)
var no_foot := RoadGrid.new()  # the roads nobody walks on: the FDR Drive and its ramps
var spawn_candidates: Array[Vector2] = []  # points on wide streets, for the player start
var bmin := Vector2(INF, INF)  # extent of the mapped buildings
var bmax := Vector2(-INF, -INF)
var street_materials: Array[ShaderMaterial] = []  # streets and ground, for weather.gd's wetness

var _m_per_lon := 111320.0 * cos(deg_to_rad(ORIGIN.lat))
var _city: Node3D
var _draw_area := PackedVector2Array()  # the outline and DRAW_PAST
var _river := []  # the river and the walk along it: for paths, and for what is as wide as a street
var _walls := {}  # the footprints, for looking up (street_trim.gd)
var _greens := []  # the parks along the river
var _building_faces := {}  # tile -> Faces, while building
var _road_faces := {}
var _building_count := {}
var _walk_mat: ShaderMaterial
var _road_mat: ShaderMaterial

## The triangles of one mesh being put together.
class Faces extends RefCounted:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var uvs2 := PackedVector2Array()

	## An upright wall from a to b that looks toward `n`. These triangles are what is solid, too, and a
	## solid triangle has one side only: turned the other way, a car stops at it without any crash
	## being reported, and a ray goes right through (#131). So their corners run clockwise, seen from
	## where `n` points, whichever way the outline runs. `ua` and `ub` are the UVs at a and at b.
	func wall(a: Vector2, b: Vector2, from_y: float, to_y: float, n: Vector2, ua: Vector2, ub: Vector2) -> void:
		if (b - a).cross(n) > 0.0:
			var c := a
			a = b
			b = c
			var uc := ua
			ua = ub
			ub = uc
		var a0 := Vector3(a.x, from_y, a.y)
		var b1 := Vector3(b.x, to_y, b.y)
		verts.append_array([a0, Vector3(b.x, from_y, b.y), b1, a0, b1, Vector3(a.x, to_y, a.y)])
		uvs.append_array([ua, ub, ub, ua, ub, ua])
		var up := Vector3(n.x, 0, n.y)
		normals.append_array([up, up, up, up, up, up])

	func mesh(mat: Material) -> ArrayMesh:
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = verts
		a[Mesh.ARRAY_NORMAL] = normals
		a[Mesh.ARRAY_COLOR] = colors
		if not uvs.is_empty():
			a[Mesh.ARRAY_TEX_UV] = uvs
			a[Mesh.ARRAY_TEX_UV2] = uvs2
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		m.surface_set_material(0, mat)
		return m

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
	_draw_area = Outline.grown(DRAW_PAST)
	_river = [Waterfront.river_side(0.0), Waterfront.river_side(ROAD_WIDTHS.pedestrian * 0.5)]
	var footprints := []
	var ways := []
	var parks := []  # the riverside ones, for the grass
	for el in data.elements:
		if typeof(el) != TYPE_DICTIONARY or el.get("type") != "way" or not el.has("geometry"):
			continue
		var tags: Dictionary = el.tags if typeof(el.get("tags")) == TYPE_DICTIONARY else {}
		var pts := _way_points(el.geometry)
		if pts.is_empty():
			stats.skipped += 1  # malformed geometry (a downloaded or edited file): leave the way out
			continue
		if int(el.get("id", 0)) in Waterfront.Data.GREENS:
			parks.append(pts)
		if tags.has("building") and (String(tags.building) in ["roof", "canopy", "carport"] or StreetTrim.is_underground(tags)):
			continue
		if not (tags.has("building") or ROAD_WIDTHS.has(tags.get("highway"))) or not Outline.touches(pts):
			continue
		if tags.has("building"):
			if _add_building(pts, tags, int(el.get("id", 0))):
				stats.buildings += 1
				var tile := _tile_for(pts)
				_building_count[tile] = _building_count.get(tile, 0) + 1
				footprints.append(pts)
				for q in pts:
					bmin = bmin.min(q)
					bmax = bmax.max(q)
			else:
				stats.skipped += 1
		elif StreetTrim.length_of(pts) > 0.1:
			ways.append({"pts": pts, "w": ROAD_WIDTHS[tags.highway], "tags": tags})
	_walls = StreetTrim.index_of(footprints)
	var stubs := StreetTrim.bridge_stubs(ways.filter(func(way): return way.w >= 8.0))
	var count := 0
	for way in ways:
		count = _add_street(way, count, stubs.has(way))
	if not no_foot.segs.is_empty():
		_taper_ramps(ways)
		var turn := PackedVector2Array(Waterfront.Data.TURNAROUND)
		_lay(turn, 7.0, false, true)
		_add_segs(turn, 7.0, false)
		traffic_paths.append({"pts": turn, "w": 7.0, "oneway": true, "fast": false, "foot": false})
		_greens = parks
		Waterfront.lay_ground(self, parks)
	traffic_paths = StreetTrim.drop_dead_ends(StreetTrim.drop_scraps(traffic_paths, SCRAP))
	foot_paths = traffic_paths.filter(func(tp): return tp.foot)

	roads.build()
	no_foot.build()
	_add_backdrop()
	_add_ground()
	_add_tiles()

## Draws a street or path and takes what gameplay needs from it, without the stretches
## inside buildings (street_trim.gd). `count` is how many samples the streets before it
## had; returns that with its own. A `stub` led only to a bridge: it is drawn, but closed.
func _add_street(way: Dictionary, count: int, stub := false) -> int:
	var w: float = way.w
	var kind: String = way.tags.highway
	var drive := kind in ONE_WAY  # the FDR and the ramps: for cars only, or too short for anything else
	var fast := kind == "motorway"
	# The bridges and the raised part of the FDR are world/waterfront.gd's.
	if StreetTrim.is_bridge(way.tags) or (StreetTrim.is_hidden(way.tags) and not fast):
		return count + (_samples_on(way).size() if w >= 9.0 and not drive else 0)
	# Only streets are trimmed: a path into a building is a doorstep, and nobody drives on it.
	var pieces := StreetTrim.trim_one(way, _walls) if w >= 5.0 else [way]
	if fast:
		var ramp := Waterfront.viaduct_foot()
		pieces = StreetTrim.without(way, StreetTrim.spans_in(way.pts, func(_box): return [ramp]))
	var near_line := Outline.side(way.pts) != Outline.ALL_IN
	var foot := not kind in NO_FOOT
	if foot:
		pieces = _off_the_boards(pieces, w)
	var drawn := false
	for piece in pieces:
		for bit in StreetTrim.clip(piece, _draw_area) if near_line else [piece]:
			drawn = true
			if w >= 5.0:
				_lay(bit.pts, w, fast, drive)
				_add_segs(bit.pts, w, foot)
			else:
				_add_path(bit.pts, w)
	stats.roads += 1 if drawn else 0
	if w < 9.0 and not drive:
		return count
	var kept := []
	for piece in pieces:
		kept.append_array(StreetTrim.clip(piece, Outline.POLY) if near_line else [piece])
	if drive:
		for piece in kept:
			for lane in StreetTrim.lanes(piece, _walls, TrafficCar.lane_of(w * 0.5)):
				traffic_paths.append({"pts": lane.pts, "w": w, "oneway": true, "fast": fast, "foot": foot})
		return count
	for s in _samples_on(way):
		if not stub and kept.any(func(k): return s.at >= k.from and s.at <= k.to) and not StreetTrim.inside(s.p, _walls):
			street_samples.append({"p": s.p, "dir": s.dir, "w": w, "i": count, "span": s.span, "name": String(way.tags.get("name", ""))})
		count += 1
	if stub:
		return count
	for piece in kept:
		for p in piece.pts:
			spawn_candidates.append(p)
		for lane in StreetTrim.lanes(piece, _walls, TrafficCar.lane_of(w * 0.5)):
			traffic_paths.append({"pts": lane.pts, "w": w, "oneway": false, "fast": false, "foot": true})
		if way.tags.has("name"):
			var last: int = piece.pts.size() - 1
			for e in [0, last]:
				if not piece.cut[0 if e == 0 else 1]:  # a cut end is no corner
					var nb := 1 if e == 0 else last - 1
					sign_spots.append({"name": String(way.tags.name), "p": piece.pts[e], "dir": (piece.pts[e] - piece.pts[nb]).normalized(), "w": w})
	return count

## The pieces of a street or path without what of them is on the riverside walk or past it.
func _off_the_boards(pieces: Array, w: float) -> Array:
	if _river.is_empty():
		return pieces
	var side: PackedVector2Array = _river[0 if w < 5.0 else 1]
	var out := []
	for piece in pieces:
		# Few get there: one look at the whole of it, before one at each stretch.
		if Geometry2D.intersect_polyline_with_polygon(piece.pts, side).is_empty():
			out.append(piece)
		else:
			out.append_array(StreetTrim.without(piece, StreetTrim.spans_in(piece.pts, func(_box): return [side])))
	return out

## Adds a line of road surface to the lookups. A fourth value false means nobody walks there.
func _add_segs(pts: PackedVector2Array, w: float, foot: bool) -> void:
	for i in pts.size() - 1:
		if foot:
			roads.segs.append([pts[i], pts[i + 1], w * 0.5])
		else:
			roads.segs.append([pts[i], pts[i + 1], w * 0.5, false])
			no_foot.segs.append([pts[i], pts[i + 1], w * 0.5])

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
			out.append({"p": pts[i].lerp(pts[i + 1], t), "dir": (pts[i + 1] - pts[i]).normalized(), "at": at + seg_len * t, "span": seg_len / n})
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

## The tile a building belongs to: the one with the middle of its box.
static func _tile_for(pts: PackedVector2Array) -> Vector2i:
	return Tiles.tile_of(StreetTrim.box_of(pts).get_center())

static func _faces_in(all: Dictionary, tile: Vector2i) -> Faces:
	if not all.has(tile):
		all[tile] = Faces.new()
	return all[tile]

func _add_building(pts: PackedVector2Array, tags: Dictionary, id: int) -> bool:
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

	var own := Vector2(h, rng.randf())
	var house := Fuller.house(pts, h, own.y, tags)
	var top := Fuller.roof_of(pts, h) if base < 0.5 else {}
	_note_roof(pts, h, rng)
	if base < 0.5:
		var tank: bool = not tanks.is_empty() and is_equal_approx(tanks[-1].p.y, h) and Geometry2D.is_point_in_polygon(Vector2(tanks[-1].p.x, tanks[-1].p.z), pts)
		if tank and not top.is_empty():
			tanks[-1].p.y = top.y
		var stood := _furnish_roof(top.get("inner", pts), h, id, tank, top.get("y", h))
		if not top.is_empty():
			full_roofs.append({"pts": top.inner, "y": top.y, "id": id, "stood": stood, "house": house})
	# Walls. Orientation decides which way is "outside".
	var ccw := _signed_area(pts) > 0.0
	var f := _faces_in(_building_faces, _tile_for(pts))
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
		if base < 0.5 and edge.length() >= 1.6:
			front_walls.append([a, b, n2])
		if base < 0.5 and edge.length() >= 6.5:
			shop_edges.append([a, b, n2, own.y])
		f.colors.append_array([col, col, col, col, col, col])
		# For shaders/facade.gdshader: meters along the wall and its length (less than 0 where the
		# meters run against those of the storefronts), the building's height and a number of its own.
		var l := edge.length()
		var ll := l if edge.dot(Vector2(-n2.y, n2.x)) > 0.0 else -l
		if base < 0.5 and l > 3.0 and h > 7.5:
			upper_walls.append({"a": a, "along": edge / l, "n": n2, "l": l, "h": h, "seed": own.y, "house": house})
		if base < 0.5 and l >= 7.0 and h > 13.0 and h < 30.0 and rng.randf() < 0.42:
			# As the shader lays out the windows: between the two in the middle.
			var bays := maxf(1.0, floorf(l / lerpf(2.0, 2.9, own.y) + 0.35))
			escapes.append({"p": a + edge / bays * floorf(bays * 0.5), "n": n2, "w": minf(l / bays * 2.0 - 0.25, 5.2), "floors": int((h - 1.0) / LEVEL_HEIGHT)})
		f.wall(a, b, base, h, n2, Vector2(0, ll), Vector2(l, ll))
		f.uvs2.append_array([own, own, own, own, own, own])

	# Roof.
	if not top.is_empty():
		_add_roof(f, top, pts, h, col.darkened(0.35), own)
		return true
	var tris := Geometry2D.triangulate_polygon(pts)
	if tris.is_empty():
		return true  # walls only for broken outlines
	col = col.darkened(0.35)
	var way := Fuller.along(pts)
	for i in tris:
		f.verts.append(Vector3(pts[i].x, h, pts[i].y))
		f.normals.append(Vector3.UP)
		f.colors.append(col)
		f.uvs.append(Vector2((pts[i] - pts[0]).dot(way), (pts[i] - pts[0]).dot(way.orthogonal())))
		f.uvs2.append(own + Vector2(1, 0))  # under its height: no stone along the edge
	return true

## A roof with a low wall round it (world/fuller.gd, roof_of). UV: meters along the building and across
## it, 0 across on the inside of the wall, so that the shader draws plain brick there.
func _add_roof(f: Faces, top: Dictionary, pts: PackedVector2Array, h: float, col: Color, own: Vector2) -> void:
	var way := Fuller.along(pts)
	var aside := way.orthogonal()
	var from := f.verts.size()
	for part in [[top.floor, top.y], [top.ring, h]]:
		var y: float = part[1]
		for p: Vector2 in part[0]:
			f.verts.append(Vector3(p.x, y, p.y))
			f.normals.append(Vector3.UP)
			f.uvs.append(Vector2((p - pts[0]).dot(way), (p - pts[0]).dot(aside)))
	var inner: PackedVector2Array = top.inner
	for i in inner.size():
		var a := inner[i]
		var b := inner[(i + 1) % inner.size()]
		var n := (b - a).orthogonal().normalized()
		if not Geometry2D.is_point_in_polygon((a + b) * 0.5 + n * 0.02, inner):
			n = -n
		f.wall(a, b, top.y, h, n, Vector2.ZERO, Vector2(a.distance_to(b), 0))
	for k in f.verts.size() - from:
		f.colors.append(col)
		f.uvs2.append(own)

## A water tank on about a third of the bigger roofs, where one has room.
func _note_roof(pts: PackedVector2Array, h: float, rng: RandomNumberGenerator) -> void:
	if h < 15.0 or absf(_signed_area(pts)) < 190.0 or rng.randf() > 0.38:
		return
	var mid := Vector2.ZERO
	for p in pts:
		mid += p / pts.size()
	for k in 5:
		if not Geometry2D.is_point_in_polygon(mid + (Vector2.ZERO if k == 0 else Vector2(2.4, 0).rotated(k * PI / 2)), pts):
			return
	tanks.append({"p": Vector3(mid.x, h, mid.y), "turn": rng.randf() * TAU, "size": rng.randf_range(0.85, 1.25)})

## What stands on a roof: the stairs' head, chimneys, vents, an antenna or a dish. Its own random
## numbers, and all of it inside the walls. `tank`: there is a water tank in the middle. `y`: how high
## it stands. Returns where: [Vector3(x, y, meters round it)].
func _furnish_roof(pts: PackedVector2Array, h: float, id: int, tank: bool, y: float) -> Array:
	if h < 6.0 or h > 45.0 or absf(_signed_area(pts)) < 70.0:
		return []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([id, "roof"])
	var box := Rect2(pts[0], Vector2.ZERO)
	var along := Vector2.RIGHT
	var longest := 0.0
	var middle := Vector2.ZERO
	for i in pts.size():
		box = box.expand(pts[i])
		middle += pts[i] / pts.size()
		var e := pts[(i + 1) % pts.size()] - pts[i]
		if e.length() > longest:
			longest = e.length()
			along = e.normalized()
	var turn := -along.angle()
	var stood := [Vector3(middle.x, middle.y, 2.4)] if tank else []
	for w in [["hut", 0.75, 2.2], ["chimney", 0.8, 0.8], ["chimney", 0.35, 0.8], ["vent", 0.7, 0.5], ["vent", 0.5, 0.5], ["antenna", 0.75, 0.7], ["antenna", 0.35, 0.7], ["dish", 0.3, 0.6]]:
		if rng.randf() > w[1]:
			continue
		for go in 5:
			var p := box.position + Vector2(rng.randf(), rng.randf()) * box.size
			var quarter := rng.randi() % 4 * PI / 2
			if not [Vector2.ZERO, Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1), Vector2(0.7, 0.7), Vector2(-0.7, 0.7), Vector2(0.7, -0.7), Vector2(-0.7, -0.7)].all(func(o): return Geometry2D.is_point_in_polygon(p + o * w[2], pts)):
				continue
			if stood.any(func(o): return Vector2(o.x, o.y).distance_to(p) < o.z + w[2]):
				continue
			stood.append(Vector3(p.x, p.y, w[2]))
			roof_things.append({"kind": w[0], "p": Vector3(p.x, y, p.y), "turn": rng.randf() * TAU if w[0] in ["antenna", "vent"] else turn + quarter, "size": rng.randf_range(0.9, 1.1)})
			break
	return stood

## Three rows of anonymous blocks just past the outline's land edges, so the city doesn't
## end in an empty plain; the river side stays open. A block is left out where it would
## stand in the outline or a real building, and, in the two nearer rows, on a street; the
## outer row closes off street views, like a far T-junction.
func _add_backdrop() -> void:
	var keep := shop_edges.size()
	var keep_walls := front_walls.size()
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
			if _add_building(quad, {"height": str(h)}, id):
				n += 1
	front_walls.resize(keep_walls)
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
	for poly in [Outline.POLY] + Waterfront.kept_clear() + StreetTrim.near(box, _walls):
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

static func _signed_area(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5

## Has a stretch of street drawn as roadway (world/ground.gd).
func _lay(pts: PackedVector2Array, width: float, fast: bool, oneway: bool) -> void:
	streets.append({"pts": pts, "w": width, "fast": fast, "oneway": oneway})
	stats.road_length += StreetTrim.length_of(pts)

## Draws a footpath, a little above the ground. Beside a street the shader leaves it out.
func _add_path(pts: PackedVector2Array, width: float) -> void:
	var y := 0.04
	var along := 0.0
	var col := Color(0.5, 0.48, 0.46)
	var hw := width * 0.5
	# UV = (metres along, metres across from centre); UV2.x = half width, or -1 on joint caps.
	for i in pts.size() - 1:
		var a := pts[i]
		var b := pts[i + 1]
		var d := (b - a)
		var seg := d.length()
		if seg < 0.01:
			continue
		var side := Vector2(-d.y, d.x).normalized() * hw
		_add_flat(PackedVector2Array([a + side, b + side, b - side, a - side]),
			PackedVector2Array([Vector2(along, hw), Vector2(along + seg, hw), Vector2(along + seg, -hw), Vector2(along, -hw)]), hw, y, col)
		along += seg
		stats.road_length += seg
		stats.path_length += seg
		if i < pts.size() - 2:
			var corner := bend(a, b, pts[i + 2], hw)
			if not corner.is_empty():
				var uvs := PackedVector2Array()
				uvs.resize(corner.size())
				_add_flat(corner, uvs, -1.0, y + 0.002, col)

## What fills the corner of a street `hw` metres to either side at b, on its way from a to c:
## round on the outside, and where its two stretches overlap on the inside, so that no gap
## shows, no corner sticks out past the edges, and no lane lines cross. Empty if it runs straight.
static func bend(a: Vector2, b: Vector2, c: Vector2, hw: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var f := (b - a).normalized()
	var g := (c - b).normalized()
	var turn := f.angle_to(g)
	if f == Vector2.ZERO or g == Vector2.ZERO or absf(turn) < 0.005:
		return out
	var from := f.orthogonal() * hw * (1.0 if f.orthogonal().dot(g) < 0.0 else -1.0)  # the outer side
	var steps := maxi(1, ceili(absf(turn) / 0.3))
	for k in steps + 1:
		out.append(b + from.rotated(turn * k / steps))
	if absf(turn) < 0.25:  # hardly a bend: the lines run on through it
		out.append(b)
		return _as_strips(out)
	out.append(b - from)
	var reach := hw * tan(absf(turn) * 0.5)
	if reach < minf(a.distance_to(b), b.distance_to(c)):
		out.append(b - from.rotated(turn * 0.5) / cos(turn * 0.5))
	out.append(b - from.rotated(turn))
	return _as_strips(out)

## A flat piece's corners in the same order round as the streets' own (_add_road). The other
## way round it would be lit from the other side, and show as a patch.
static func _as_strips(pts: PackedVector2Array) -> PackedVector2Array:
	if _signed_area(pts) > 0.0:
		pts.reverse()
	return pts

## Where a ramp of the FDR goes on from the end of a wider street, a wedge from the width of
## the one to that of the other, instead of a step in the edge.
func _taper_ramps(streets: Array) -> void:
	var ramps := streets.filter(func(way): return String(way.tags.highway) in NO_FOOT and not StreetTrim.is_bridge(way.tags))
	var least: float = ramps.reduce(func(w, way): return minf(w, way.w), INF)
	var wider := streets.filter(func(way): return way.w > least and not StreetTrim.is_bridge(way.tags))
	for ramp in ramps:
		var back: PackedVector2Array = ramp.pts.duplicate()
		back.reverse()
		for pts: PackedVector2Array in [ramp.pts, back]:
			var on := (pts[1] - pts[0]).normalized()
			var wide := {}
			for way in wider:
				if is_same(way, ramp) or way.w <= ramp.w:
					continue
				for ends in [[way.pts[-1], way.pts[-2]], [way.pts[0], way.pts[1]]]:
					var into: Vector2 = (ends[0] - ends[1]).normalized()
					if ends[0].distance_to(pts[0]) < 1.0 and into.dot(on) > 0.9 and (wide.is_empty() or way.w > wide.w):
						wide = {"w": way.w, "dir": into}
			if wide.is_empty():
				continue
			var start := pts[0]
			var from := 0.0
			var cut := _goes_on(wider, ramp, pts[0], on)
			if not cut.is_empty() and cut.w >= wide.w:
				if cut.at < 0.0:
					continue  # the wide road runs on beside the ramp: no edge to mend
				from = cut.at
				start = cut.p
				wide.dir = cut.dir
			var line := StreetTrim._slice(pts, from, minf(from + (wide.w - ramp.w) * 1.5, StreetTrim.length_of(pts)))
			var n0: Vector2 = wide.dir.orthogonal() * wide.w * 0.5
			var n1: Vector2 = (line[-1] - line[-2]).normalized().orthogonal() * ramp.w * 0.5
			# In short steps, each a little narrower than the last.
			var steps := maxi(1, ceili(StreetTrim.length_of(line)))
			for i in steps:
				var t := (i + 0.5) / steps
				var mid := start.lerp(line[-1], t)
				var on_way := (line[-1] - start).normalized() * 0.5
				_lay(PackedVector2Array([mid - on_way, mid + on_way]), n0.lerp(n1, t).length() * 2.0, false, true)

## A road in `ways` wider than `ramp` that goes on from p the same way as it does, `on`: where it stops
## at the viaduct's foot, as {w, at: metres from p, p, dir}, with `at` -1 if it doesn't. Empty if
## there is no such road.
func _goes_on(ways: Array, ramp: Dictionary, p: Vector2, on: Vector2) -> Dictionary:
	for way in ways:
		if is_same(way, ramp) or way.w <= ramp.w:
			continue
		var pts: PackedVector2Array = way.pts.duplicate()
		if pts[-1].distance_to(p) < 1.0:
			pts.reverse()
		if pts[0].distance_to(p) >= 1.0 or (pts[1] - pts[0]).normalized().dot(on) < 0.9:
			continue
		var gone := StreetTrim.spans_in(pts, func(_box): return [Waterfront.viaduct_foot()])
		if gone.is_empty():
			return {"at": -1.0, "w": way.w}
		var line := StreetTrim._slice(pts, 0.0, gone[0].x)
		if line.size() < 2:
			return {"at": 0.0, "w": way.w, "p": p, "dir": on}
		return {"at": gone[0].x, "w": way.w, "p": line[-1], "dir": (line[-1] - line[-2]).normalized()}
	return {}

## Adds a flat piece of street, cut where it crosses from one tile to the next. Streets overlap
## at every crossing, at one height, and which one shows there goes by their order in the mesh:
## cut exactly at the edges, they only ever overlap within one mesh, in the same order.
func _add_flat(pts: PackedVector2Array, uvs: PackedVector2Array, uv2: float, y: float, col: Color) -> void:
	var box := StreetTrim.box_of(pts)
	var c0 := Tiles.tile_of(box.position)
	var c1 := Tiles.tile_of(box.end)
	if c0 == c1:
		_add_piece(c0, pts, uvs, uv2, y, col)
		return
	var right := [pts, uvs]
	for x in range(c0.x, c1.x + 1):
		var column := right
		if x < c1.x:
			var halves := cut_at(right[0], right[1], 0, (x + 1) * Tiles.SIZE)
			column = halves[0]
			right = halves[1]
		for z in range(c0.y, c1.y + 1):
			var piece := column
			if z < c1.y:
				var halves := cut_at(column[0], column[1], 1, (z + 1) * Tiles.SIZE)
				piece = halves[0]
				column = halves[1]
			_add_piece(Vector2i(x, z), piece[0], piece[1], uv2, y, col)

## Adds a flat piece of ground in a colour of its own (shaders/sidewalk.gdshader), convex.
func add_flat(pts: PackedVector2Array, y: float, col: Color) -> void:
	var uvs := PackedVector2Array()
	uvs.resize(pts.size())
	_add_flat(pts, uvs, -1.0, y, col)

func _add_piece(tile: Vector2i, pts: PackedVector2Array, uvs: PackedVector2Array, uv2: float, y: float, col: Color) -> void:
	if pts.size() < 3:
		return
	var f := _faces_in(_road_faces, tile)
	for i in range(1, pts.size() - 1):
		for k in [0, i, i + 1]:
			f.verts.append(Vector3(pts[k].x, y, pts[k].y))
			f.normals.append(Vector3.UP)
			f.colors.append(col)
			f.uvs.append(uvs[k])
			f.uvs2.append(Vector2(uv2, 0.0))

## A convex shape cut in two along x = at (axis 0) or y = at (axis 1): [[pts, uvs] below,
## [pts, uvs] above]. Both halves get the very same points on the line, so no crack shows.
static func cut_at(pts: PackedVector2Array, uvs: PackedVector2Array, axis: int, at: float) -> Array:
	var low := [PackedVector2Array(), PackedVector2Array()]
	var high := [PackedVector2Array(), PackedVector2Array()]
	for i in pts.size():
		var p := pts[i]
		if p[axis] <= at:
			low[0].append(p)
			low[1].append(uvs[i])
		if p[axis] >= at:
			high[0].append(p)
			high[1].append(uvs[i])
		var j := (i + 1) % pts.size()
		var q := pts[j]
		if (p[axis] < at and q[axis] > at) or (p[axis] > at and q[axis] < at):
			var t := (at - p[axis]) / (q[axis] - p[axis])
			var m := p.lerp(q, t)
			m[axis] = at
			var uv := uvs[i].lerp(uvs[j], t)
			for half in [low, high]:
				half[0].append(m)
				half[1].append(uv)
	return [low, high]

func _add_ground() -> void:
	var area := Outline.bounds().grow(GROUND_PAST)
	var size := area.size
	var mid := Vector3(area.get_center().x, 0, area.get_center().y)
	# Sidewalk concrete everywhere off-street, as far as the river. The collider runs on under
	# the water: whoever gets out there is put back (player.gd, drivable_car.gd), not dropped.
	ground = Ground.make(streets)
	Ground.now = ground
	_walk_mat = Art.ground_material("sidewalk")
	_walk_mat.render_priority = UNDERFOOT
	_road_mat = Art.ground_material("street")
	street_materials.append_array([_walk_mat, _road_mat])
	for mat in street_materials:
		ground.dress(mat)
	var f := Faces.new()
	var road := Faces.new()
	var rect := PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), area.end, Vector2(area.position.x, area.end.y)])
	for land in Geometry2D.clip_polygons(rect, Waterfront.water_area()):
		for i in Geometry2D.triangulate_polygon(land):
			f.verts.append(Vector3(land[i].x, 0, land[i].y))
			f.normals.append(Vector3.UP)
			f.colors.append(Color.WHITE)
	road.verts = Transform3D(Basis(), Vector3(0, -Ground.CURB, 0)) * f.verts
	road.normals = f.normals
	road.colors = f.colors
	# Flat on the ground, they have no shadow to cast.
	_add_mesh(_city, f.mesh(_walk_mat), "Ground").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add_mesh(_city, road.mesh(_road_mat), "Roadway").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, 1, size.y)
	cs.shape = box
	cs.position = mid + Vector3(0, -0.5, 0)
	body.add_child(cs)
	_city.add_child(body)

## Puts what was collected for each tile into the city.
func _add_tiles() -> void:
	if not _building_faces.is_empty():
		facade_material = Art.facade_material()
	var path_mat := Art.ground_material("sidewalk")
	path_mat.set_shader_parameter("pieces", true)
	path_mat.render_priority = UNDERFOOT + 1
	var paint_mat := Art.ground_material("road_paint")
	for mat in [path_mat, paint_mat]:
		ground.dress(mat)
		street_materials.append(mat)
	var paint: Dictionary = ground.mark_meshes(paint_mat, Tiles.tile_of)
	for tile in _building_faces.keys() + _road_faces.keys() + paint.keys():
		if tiles.has(tile):
			continue
		var node := tile_node(tile)
		node.set_meta("buildings", _building_count.get(tile, 0))
		# Its points are in map metres, as the shaders take them, so the node stays at the origin.
		if _building_faces.has(tile):
			var f: Faces = _building_faces[tile]
			_add_mesh(node, f.mesh(facade_material), "Buildings")
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(f.verts)
			var cs := CollisionShape3D.new()
			cs.shape = shape
			var body := StaticBody3D.new()
			body.name = "Walls"
			body.add_child(cs)
			node.add_child(body)
		if _road_faces.has(tile):
			# Flat on the ground, they have no shadow to cast.
			_add_mesh(node, _road_faces[tile].mesh(path_mat), "Roads").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if paint.has(tile):
			_add_mesh(node, paint[tile], "Paint").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_building_faces.clear()
	_road_faces.clear()

## A tile's node, made if there is nothing in it yet.
func tile_node(tile: Vector2i) -> Node3D:
	if not tiles.has(tile):
		var node := Node3D.new()
		node.name = "Tile_%d_%d" % [tile.x, tile.y]
		_city.add_child(node)
		tiles[tile] = node
	return tiles[tile]

## True if p is on the grass along the river.
func on_grass(p: Vector2) -> bool:
	return _greens.any(func(g): return Geometry2D.is_point_in_polygon(p, g))

## True if p is inside a building.
func in_building(p: Vector2) -> bool:
	return StreetTrim.inside(p, _walls)

static func _add_mesh(parent: Node3D, mesh: ArrayMesh, node_name: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	parent.add_child(mi)
	return mi
