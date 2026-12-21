extends RefCounted
## Turns OpenStreetMap ways into the grey-box city: building and street meshes,
## the ground, and a ring of backdrop blocks. Also collects what gameplay needs
## from the map: street segments, street samples, storefront walls, corner sign
## spots and drivable paths.

## The mapped area: East Houston St south to past Grand St, Eldridge St east to Pitt St.
## About twice the first map, so a rival crew's turf and a car chase fit.
const BBOX := {"south": 40.7155, "west": -73.9925, "north": 40.7225, "east": -73.9820}
## Where the player starts: the busy first blocks around Delancey, Rivington and
## Orchard (the first map's middle), not the middle of the bigger box.
const START_AT := {"lat": 40.7200, "lon": -73.98875}
## Map metres are measured from here: the middle of the M1 map. Fixed, whatever BBOX
## covers, because saves, the baked places and the zones (world/world_data.gd) all hold them.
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

const RoadGrid := preload("res://scripts/road_grid.gd")

var stats := {"buildings": 0, "roads": 0, "skipped": 0}
var sign_spots: Array = []  # street ends, for corner signs
var shop_edges: Array = []  # [a, b, outward normal] for ground-floor walls
var roads := RoadGrid.new()  # every street surface
var street_samples: Array = []  # [{p: Vector2, dir: Vector2, w: float}]
var traffic_paths: Array = []  # [{pts: PackedVector2Array, w: float}] for drivable streets
var spawn_candidates: Array[Vector2] = []  # points on wide streets, for the player start
var bmin := Vector2(INF, INF)  # extent of the mapped buildings
var bmax := Vector2(-INF, -INF)
var street_materials: Array[ShaderMaterial] = []  # streets and ground, for weather.gd's wetness

var _m_per_lon := 111320.0 * cos(deg_to_rad(ORIGIN.lat))
var _city: Node3D

## The player's start area (START_AT) in map metres; places.gd's "start" is found near it.
func start_anchor() -> Vector2:
	return to_local_xz(START_AT.lat, START_AT.lon)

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

	for el in data.elements:
		if typeof(el) != TYPE_DICTIONARY or el.get("type") != "way" or not el.has("geometry"):
			continue
		var tags: Dictionary = el.tags if typeof(el.get("tags")) == TYPE_DICTIONARY else {}
		var pts := _way_points(el.geometry)
		if pts.is_empty():
			stats.skipped += 1  # malformed geometry (a downloaded or edited file): leave the way out
			continue
		if tags.has("building") and String(tags.building) in ["roof", "canopy", "carport"]:
			continue
		if tags.has("building"):
			if _add_building(bst, pts, tags, int(el.get("id", 0))):
				stats.buildings += 1
				for q in pts:
					bmin = bmin.min(q)
					bmax = bmax.max(q)
			else:
				stats.skipped += 1
		elif tags.has("highway") and ROAD_WIDTHS.has(tags.highway):
			var w: float = ROAD_WIDTHS[tags.highway]
			# Ground is y 0. Footways and streets sit well apart so they never z-fight.
			var y := 0.08 if w >= 5.0 else 0.04
			_add_road(rst, pts, w, y, w >= 5.0)
			if w >= 5.0:
				for i in pts.size() - 1:
					roads.segs.append([pts[i], pts[i + 1], w * 0.5])
			stats.roads += 1
			if w >= 9.0:
				for p in pts:
					spawn_candidates.append(p)
				if pts.size() >= 2:
					traffic_paths.append({"pts": pts, "w": w})
			if w >= 9.0:
				for i in pts.size() - 1:
					var seg_len := pts[i].distance_to(pts[i + 1])
					var n := int(seg_len / 15.0)
					for k in n:
						var t := (k + 0.5) / n
						street_samples.append({"p": pts[i].lerp(pts[i + 1], t), "dir": (pts[i + 1] - pts[i]).normalized(), "w": w})
			if tags.has("name") and w >= 9.0:
				for e in [0, pts.size() - 1]:
					var nb := 1 if e == 0 else pts.size() - 2
					sign_spots.append({"name": String(tags.name), "p": pts[e], "dir": (pts[e] - pts[nb]).normalized(), "w": w})

	roads.build()
	_add_backdrop(bst)
	_add_ground()
	_add_mesh(bst.commit(), Art.facade_material(), true, "Buildings")
	var street_mat := Art.street_material(true)
	street_materials.append(street_mat)
	_add_mesh(rst.commit(), street_mat, false, "Roads")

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

func _add_backdrop(st: SurfaceTool) -> void:
	# Three rows of anonymous blocks just past the map edge, so the city doesn't end in
	# an empty plain. They ring the mapped buildings (OSM streets run on past them),
	# and any block a street would cross is left out so the streets stay open.
	var lo := bmin
	var hi := bmax
	if lo.x > hi.x:
		return
	var keep := shop_edges.size()
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var id := 900000
	var n := 0
	for row in 3:
		var off: float = [8.0, 42.0, 80.0][row]
		var depth: float = [26.0, 30.0, 34.0][row]
		for side in 4:
			var horizontal := side < 2  # blocks along an x-running edge
			var from: float = (lo.x if horizontal else lo.y) - off - depth
			var to: float = (hi.x if horizontal else hi.y) + off + depth
			var t := from
			while t < to:
				var w := rng.randf_range(16.0, 30.0)
				var a: Vector2
				var b: Vector2
				match side:
					0: a = Vector2(t, lo.y - off - depth); b = Vector2(t + w, lo.y - off)
					1: a = Vector2(t, hi.y + off); b = Vector2(t + w, hi.y + off + depth)
					2: a = Vector2(lo.x - off - depth, t); b = Vector2(lo.x - off, t + w)
					_: a = Vector2(hi.x + off, t); b = Vector2(hi.x + off + depth, t + w)
				t += w + rng.randf_range(0.0, 3.0)
				# The outer ring closes off street views, like a far T-junction.
				var blocked := row < 2 and roads.street_crosses(Rect2(a, b - a).grow(2.0))
				if blocked:
					continue
				var pts := PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])
				var h := rng.randf_range(13.0, 24.0) + mini(row, 1) * rng.randf_range(4.0, 16.0) + (6.0 if row == 2 else 0.0)
				id += 1
				if _add_building(st, pts, {"height": str(h)}, id):
					n += 1
	shop_edges.resize(keep)  # no storefronts or signs out here
	print("BACKDROP blocks=%d" % n)

func _signed_area(pts: PackedVector2Array) -> float:
	var s := 0.0
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		s += a.x * b.y - b.x * a.y
	return s * 0.5

func _add_road(st: SurfaceTool, pts: PackedVector2Array, width: float, y: float, is_street: bool) -> void:
	var col := Color(0.38, 0.38, 0.39) if is_street else Color(0.5, 0.48, 0.46)
	st.set_color(col)
	var hw := width * 0.5
	# UV = (metres along, metres across from centre); UV2.x = half width, or -1 on joint caps
	# so the street shader draws lane markings only on the straight runs.
	var along := 0.0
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
	var size := Vector2((BBOX.east - BBOX.west) * _m_per_lon, (BBOX.north - BBOX.south) * M_PER_LAT) * 1.6
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	plane.material = Art.street_material(false)  # sidewalk concrete everywhere off-street
	street_materials.append(plane.material)
	mi.mesh = plane
	mi.name = "Ground"
	_city.add_child(mi)
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x, 1, size.y)
	cs.shape = box
	cs.position.y = -0.5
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
