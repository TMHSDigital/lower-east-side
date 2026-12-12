extends Node3D
## Builds a grey-box Lower East Side from OpenStreetMap data.
## Data order: res://data/les.json (bundled) -> user://les_cache.json -> live
## download from the Overpass API (saved to the cache for next time).

const BBOX := {"south": 40.7175, "west": -73.9925, "north": 40.7225, "east": -73.9850}
const OVERPASS_URL := "https://overpass-api.de/api/interpreter"
const BUNDLED_PATH := "res://data/les.json"
const CACHE_PATH := "user://les_cache.json"
const LEVEL_HEIGHT := 3.3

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

@onready var _city: Node3D = $City
@onready var _loading_label: Label = $UI/HUD  # status text while the map loads
@onready var _player: CharacterBody3D = $Player

var _lat0 := (BBOX.south + BBOX.north) * 0.5
var _lon0 := (BBOX.west + BBOX.east) * 0.5
var _m_per_lon := 111320.0 * cos(deg_to_rad((BBOX.south + BBOX.north) * 0.5))
const M_PER_LAT := 110540.0

var stats := {"buildings": 0, "roads": 0, "skipped": 0}
var sign_spots: Array = []  # street ends, for corner signs
var shop_edges: Array = []  # [a, b, outward normal] for ground-floor walls
var road_segs: Array = []  # [a, b, half_width] for every street surface
var street_samples: Array = []  # [{p: Vector2, dir: Vector2, w: float}]
var traffic_paths: Array = []  # [{pts: PackedVector2Array, w: float}] for drivable streets
var hud
var _spawn_xz := Vector2.ZERO
var _bmin := Vector2(INF, INF)  # extent of the mapped buildings
var _bmax := Vector2(-INF, -INF)

const CarTarget := preload("res://scripts/car_target.gd")
const Fence := preload("res://scripts/fence.gd")
const CardTable := preload("res://scripts/card_table.gd")
const Business := preload("res://scripts/business.gd")
const Cop := preload("res://scripts/cop.gd")
const HUD := preload("res://scripts/hud.gd")
const MapData := preload("res://scripts/map_data.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")

func _ready() -> void:
	_read_debug_switches()
	randomize()
	var we := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we and Art.apply_sky(we.environment):
		print("ART sky=hdri")
	hud = HUD.new()
	add_child(hud)
	var text := _load_local()
	if text.is_empty():
		_loading_label.text = "Downloading Lower East Side map data from OpenStreetMap..."
		_download()
	else:
		build_city(text)

func _load_local() -> String:
	for path in [BUNDLED_PATH, CACHE_PATH]:
		if not FileAccess.file_exists(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		var why := MapData.problem(text)
		if why == "":
			return text
		push_warning("Ignoring map data in %s: %s" % [path, why])
		if path == CACHE_PATH:
			DirAccess.remove_absolute(CACHE_PATH)  # a bad cache must not block a fresh download
	return ""

func _download() -> void:
	var b := "(%f,%f,%f,%f)" % [BBOX.south, BBOX.west, BBOX.north, BBOX.east]
	var q := "[out:json][timeout:60];(way[\"building\"]%s;way[\"highway\"]%s;);out geom;" % [b, b]
	var req := HTTPRequest.new()
	add_child(req)
	req.request_completed.connect(_on_downloaded)
	var err := req.request(OVERPASS_URL, ["Content-Type: application/x-www-form-urlencoded"],
		HTTPClient.METHOD_POST, "data=" + q.uri_encode())
	if err != OK:
		_loading_label.text = "Could not start the map download (error %d)." % err

func _on_downloaded(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		_download_failed("result %d, HTTP %d" % [result, code])
		return
	var text := body.get_string_from_utf8()
	var why := MapData.problem(text)
	if why != "":
		_download_failed(why)
		return
	# Cache only data that passed the check, so one bad download can't stick.
	MapData.save_atomic(CACHE_PATH, text)
	build_city(text)

var _can_retry := false

func _download_failed(why: String) -> void:
	_loading_label.text = "Map download failed (%s). Check your connection and press R to try again." % why
	_can_retry = true

func _unhandled_key_input(event: InputEvent) -> void:
	if _can_retry and event.pressed and not event.echo and event.keycode == KEY_R:
		_can_retry = false
		_loading_label.text = "Downloading Lower East Side map data from OpenStreetMap..."
		_download()

func to_local_xz(lat: float, lon: float) -> Vector2:
	# x = east, y here = z in 3D (south is +z, so north is "forward" -z).
	return Vector2((lon - _lon0) * _m_per_lon, -(lat - _lat0) * M_PER_LAT)

func build_city(text: String) -> void:
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY or not data.has("elements"):
		_loading_label.text = "Map data was not valid OSM JSON."
		return

	var bst := SurfaceTool.new()
	bst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rst := SurfaceTool.new()
	rst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var spawn_candidates: Array[Vector2] = []

	for el in data.elements:
		if el.get("type") != "way" or not el.has("geometry"):
			continue
		var tags: Dictionary = el.get("tags", {})
		var pts := PackedVector2Array()
		for g in el.geometry:
			pts.append(to_local_xz(g.lat, g.lon))
		if tags.has("building") and String(tags.building) in ["roof", "canopy", "carport"]:
			continue
		if tags.has("building"):
			if _add_building(bst, pts, tags, int(el.get("id", 0))):
				stats.buildings += 1
				for q in pts:
					_bmin = _bmin.min(q)
					_bmax = _bmax.max(q)
			else:
				stats.skipped += 1
		elif tags.has("highway") and ROAD_WIDTHS.has(tags.highway):
			var w: float = ROAD_WIDTHS[tags.highway]
			# Ground is y 0. Footways and streets sit well apart so they never z-fight.
			var y := 0.08 if w >= 5.0 else 0.04
			_add_road(rst, pts, w, y, w >= 5.0)
			if w >= 5.0:
				for i in pts.size() - 1:
					road_segs.append([pts[i], pts[i + 1], w * 0.5])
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

	_build_road_grid()
	_add_backdrop(bst)
	_add_ground()
	_add_mesh(bst.commit(), Art.facade_material(), true, "Buildings")
	_add_mesh(rst.commit(), Art.street_material(true), false, "Roads")
	_place_player(spawn_candidates)

	_loading_label.visible = false
	hud.set_info("Lower East Side, NYC. Goal: own a business and bank $%d.\nWASD move, Shift sprint, Space jump, E use, mouse look, Esc frees mouse\nMap data (c) OpenStreetMap contributors. Character: GDQuest Open 3D Mannequin (CC-BY 4.0)" % GameState.GOAL_CASH)
	_spawn_gameplay.call_deferred()
	print("CITY_BUILT buildings=%d roads=%d skipped=%d" % [stats.buildings, stats.roads, stats.skipped])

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
	var lo := _bmin
	var hi := _bmax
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
				var blocked := row < 2 and _street_crosses(Rect2(a, b - a).grow(2.0))
				if blocked:
					continue
				var pts := PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])
				var h := rng.randf_range(13.0, 24.0) + mini(row, 1) * rng.randf_range(4.0, 16.0) + (6.0 if row == 2 else 0.0)
				id += 1
				if _add_building(st, pts, {"height": str(h)}, id):
					n += 1
	shop_edges.resize(keep)  # no storefronts or signs out here
	print("BACKDROP blocks=%d" % n)

func _street_crosses(r: Rect2) -> bool:
	for sg in _road_segs_in(r):
		var g := r.grow(sg[2])
		var p0: Vector2 = sg[0]
		var p1: Vector2 = sg[1]
		if g.has_point(p0) or g.has_point(p1):
			return true
		var gc := [g.position, Vector2(g.end.x, g.position.y), g.end, Vector2(g.position.x, g.end.y)]
		for k in 4:
			if Geometry2D.segment_intersects_segment(p0, p1, gc[k], gc[(k + 1) % 4]) != null:
				return true
	return false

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

func _place_player(candidates: Array[Vector2]) -> void:
	# Random street point near the middle of the map, so runs differ.
	var near := candidates.filter(func(p): return p.length() < 90.0)
	if near.is_empty():
		near = candidates
	var best: Vector2 = near[randi() % near.size()] if not near.is_empty() else Vector2.ZERO
	_player.global_position = Vector3(best.x, 2.0, best.y)
	_spawn_xz = best

# ---------------------------------------------------------------- gameplay

func _is_open(p: Vector2) -> bool:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 150, p.y), Vector3(p.x, -1, p.y))
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit.is_empty() or hit.position.y < 0.5

func _on_road(p: Vector2, margin: float) -> bool:
	# True if p is on (or within margin of) any street surface, intersections included.
	# Placement calls this millions of times, so only test segments in p's grid cell.
	if margin > ROAD_GRID_PAD or _road_grid.is_empty():
		for r in road_segs:
			if Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p) < r[2] + margin:
				return true
		return false
	for i in _road_grid.get(_road_cell(p), []):
		var r: Array = road_segs[i]
		if Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p) < r[2] + margin:
			return true
	return false

# Uniform grid over road_segs. Each segment is stored in every cell its bounding box,
# grown by its half width plus ROAD_GRID_PAD, touches. Any segment within
# half_width + margin (margin <= ROAD_GRID_PAD) of a point is in that point's cell.
const ROAD_GRID_CELL := 20.0
const ROAD_GRID_PAD := 2.0
var _road_grid := {}  # Vector2i cell -> Array of indices into road_segs

func _road_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / ROAD_GRID_CELL), floori(p.y / ROAD_GRID_CELL))

func _build_road_grid() -> void:
	_road_grid.clear()
	for i in road_segs.size():
		var r: Array = road_segs[i]
		var box := Rect2(r[0], Vector2.ZERO).expand(r[1]).grow(r[2] + ROAD_GRID_PAD)
		var c0 := _road_cell(box.position)
		var c1 := _road_cell(box.end)
		for cx in range(c0.x, c1.x + 1):
			for cy in range(c0.y, c1.y + 1):
				var key := Vector2i(cx, cy)
				if not _road_grid.has(key):
					_road_grid[key] = []
				_road_grid[key].append(i)

func _road_segs_in(r: Rect2) -> Array:
	# Every segment whose half width (+ pad) reaches into the rectangle, each once.
	if _road_grid.is_empty():
		return road_segs
	var c0 := _road_cell(r.position)
	var c1 := _road_cell(r.end)
	var seen := {}
	var out := []
	for cx in range(c0.x, c1.x + 1):
		for cy in range(c0.y, c1.y + 1):
			for i in _road_grid.get(Vector2i(cx, cy), []):
				if not seen.has(i):
					seen[i] = true
					out.append(road_segs[i])
	return out

func _plate_clear(p: Vector2, r: float) -> bool:
	for i in 8:
		var d := Vector2.RIGHT.rotated(i * PI / 4) * r
		if not _ray(Vector3(p.x, 3.75, p.y), Vector3(p.x + d.x, 3.75, p.y + d.y)).is_empty():
			return false
	return true

func _ray(a: Vector3, b: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(a, b)
	q.collision_mask = 1
	return get_world_3d().direct_space_state.intersect_ray(q)

func _clearance(p: Vector2, r: float) -> int:
	# How many of 8 horizontal directions are free of walls within r metres.
	var free := 0
	for i in 8:
		var d := Vector2.RIGHT.rotated(i * PI / 4) * r
		if _ray(Vector3(p.x, 1.0, p.y), Vector3(p.x + d.x, 1.0, p.y + d.y)).is_empty():
			free += 1
	return free

func _curb_spot(s: Dictionary, side: float, gap: float):
	# Walk out from the road centre to the building line, then step back by gap.
	# Returns [spot, to_street] or null if there's no usable sidewalk.
	var perp: Vector2 = Vector2(-s.dir.y, s.dir.x) * side
	var c: Vector2 = s.p
	var hw: float = s.w * 0.5
	var hit := _ray(Vector3(c.x, 1.0, c.y), Vector3(c.x + perp.x * (hw + 12), 1.0, c.y + perp.y * (hw + 12)))
	var line := hw + 6.0  # open lot: sit 6 m from the road centreline edge
	if not hit.is_empty():
		line = Vector2(hit.position.x, hit.position.z).distance_to(c)
	var dist := line - gap
	if dist < hw + 0.8:  # building flush with the road, no sidewalk
		return null
	var spot := c + perp * dist
	if not _is_open(spot) or _on_road(spot, 0.6):
		return null
	return [spot, -perp]

func _pick(min_d: float, max_d: float, used: Array, spacing: float, gap: float, min_free: int, sides := [1.0, -1.0]):
	var cands := []
	for s in street_samples:
		for side in sides:
			var r = _curb_spot(s, side, gap)
			if r == null:
				continue
			var p: Vector2 = r[0]
			var d := p.distance_to(_spawn_xz)
			if d < min_d or d > max_d:
				continue
			var ok := true
			for u in used:
				if p.distance_to(u) < spacing:
					ok = false
					break
			if ok and _clearance(p, 1.2) >= min_free:
				cands.append([d, p, s, r[1]])
	if cands.is_empty():
		return null
	cands.sort_custom(func(a, b): return a[0] < b[0])
	var c = cands[randi() % min(cands.size(), 4)]
	used.append(c[1])
	return c

func _place(node: Node3D, p: Vector2, to_street := Vector2.ZERO) -> void:
	_city.add_child(node)
	node.global_position = Vector3(p.x, 0.0, p.y)
	node.set_meta("to_street", to_street)
	if to_street != Vector2.ZERO:
		# Face the street (+Z of the node points at the road).
		node.rotation.y = atan2(to_street.x, to_street.y)

func _snap_spawn_to_sidewalk() -> void:
	var options := []
	for s in street_samples:
		var d: float = s.p.distance_to(_spawn_xz)
		if d > 40.0:
			continue
		for side in [1.0, -1.0]:
			var r = _curb_spot(s, side, 2.2)
			if r != null and _clearance(r[0], 1.2) >= 6:
				options.append(r)
	var best = null
	if not options.is_empty():
		best = options[randi() % options.size()]
	if best != null:
		_spawn_xz = best[0]
		_player.global_position = Vector3(_spawn_xz.x, 0.3, _spawn_xz.y)
		_player.velocity = Vector3.ZERO
		# Look along the sidewalk toward the nearest corner, turned a little toward the road,
		# so the opening view shows the street and a readable sign rather than a wall.
		var ts: Vector2 = best[1]
		var along := Vector2(ts.y, -ts.x)
		var corner = null
		var cd := INF
		for sp in sign_spots:
			var dd: float = sp.p.distance_to(_spawn_xz)
			if dd < cd:
				cd = dd
				corner = sp.p
		if corner != null and along.dot(corner - _spawn_xz) < 0.0:
			along = -along
		var f := (along * 0.85 + ts * 0.5).normalized()
		_player._pivot.rotation.y = atan2(-f.x, -f.y)

func _pick_parking(min_d: float, max_d: float, used: Array, spacing: float, side: float):
	var cands := []
	for s in street_samples:
		var perp := Vector2(-s.dir.y, s.dir.x) * side
		var p: Vector2 = s.p + perp * (s.w * 0.5 - 1.6)
		var d := p.distance_to(_spawn_xz)
		if d < min_d or d > max_d or not _is_open(p):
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
	var c = cands[randi() % cands.size()]
	used.append(c[1])
	return [c[1], c[2]]

func _add_signs() -> void:
	var done := {}
	var count := 0
	var sign_used: Array = []
	for sp in sign_spots:
		var key: String = sp.name
		var placed_here := false
		for prev in done.get(key, []):
			if prev.distance_to(sp.p) < 40.0:
				placed_here = true
		if placed_here:
			continue
		# Corner: back from the street end a little, out to the sidewalk.
		var perp := Vector2(-sp.dir.y, sp.dir.x)
		# The plate turns to face the camera, so it needs open air all round at plate height.
		var plate_text := key.to_upper().replace(" STREET", " ST").replace(" AVENUE", " AV")
		var plate_w := plate_text.length() * (0.24 if Art.display_font() else 0.36) + 0.4
		var half_plate := plate_w * 0.5 + 0.35
		var spot = null
		for sgn in [1.0, -1.0]:
			var cand: Vector2 = sp.p - sp.dir * (sp.w * 0.5 + 2.0) + perp * sgn * (sp.w * 0.5 + 1.2)
			if _is_open(cand) and _clearance(cand, 0.6) >= 6 and not _on_road(cand, 0.4) and _plate_clear(cand, half_plate):
				spot = cand
				break
		if spot == null:
			continue
		# NYC corners carry both street names on one pole: stack onto a nearby pole if there is one.
		var lift := 0.0
		for other in sign_used:
			if other.distance_to(spot) < 6.0:
				spot = other
				lift += 0.85
		sign_used.append(spot)
		var pole := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.05
		cyl.bottom_radius = 0.05
		cyl.height = 3.6 + lift
		var pm := StandardMaterial3D.new()
		pm.albedo_color = Color(0.25, 0.3, 0.28)
		cyl.material = pm
		pole.mesh = cyl
		pole.position = Vector3(spot.x, (3.6 + lift) * 0.5, spot.y)
		_city.add_child(pole)
		var l := Label3D.new()
		l.text = plate_text
		l.font_size = 72
		l.pixel_size = 0.009
		l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		l.outline_size = 0
		l.modulate = Color(1, 1, 1)
		l.position = Vector3(spot.x, 3.75 + lift, spot.y)
		var bg := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(plate_w, 0.75)
		var bm := StandardMaterial3D.new()
		bm.albedo_color = Color(0.05, 0.4, 0.22)
		bm.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bm.render_priority = 0
		q.material = bm
		bg.mesh = q
		bg.position = Vector3(spot.x, 3.75 + lift, spot.y)
		_city.add_child(bg)
		l.render_priority = 2
		var df := Art.display_font()
		if df:
			l.font = df
		_city.add_child(l)
		done[key] = done.get(key, []) + [sp.p]
		count += 1
	print("SIGNS placed=%d" % count)

func _spawn_gameplay() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	_snap_spawn_to_sidewalk()
	var used: Array = [_spawn_xz]
	var placed := {}
	_add_signs()
	# Storefronts sit against the building line; the card table needs open sidewalk around it.
	var b = _pick(15, 80, used, 15, 0.5, 3)
	if b:
		var biz := Business.new()
		_place(biz, b[1], b[3])
		placed["bodega"] = biz
	var c = _pick(10, 70, used, 15, 2.0, 6)
	if c:
		var table := CardTable.new()
		_place(table, c[1], c[3])
		placed["cards"] = table
	var f = _pick(70, 180, used, 20, 0.5, 3)
	if f:
		var fence := Fence.new()
		_place(fence, f[1], f[3])
		placed["fence"] = fence
	var cars := []
	for i in 10:
		var side := 1.0 if i % 2 == 0 else -1.0
		var k = _pick_parking(15, 220, used, 22, side)
		if k == null:
			continue
		var car := CarTarget.new()
		_place(car, k[0])
		car.rotation.y = -atan2(k[1].y, k[1].x) + PI / 2  # length along the street
		cars.append(car)
	placed["cars"] = cars
	print("GAMEPLAY_SPAWNED bodega=%s cards=%s fence=%s cars=%d" % [placed.has("bodega"), placed.has("cards"), placed.has("fence"), cars.size()])
	_placed = placed
	_add_shop_signs()
	_spawn_traffic(8)
	_start_ambience()
	if _debug.get("--pose") == "edge":
		# Debug view: from the street sample nearest the east map edge, look outward.
		var best = street_samples[0]
		for ss in street_samples:
			if ss.p.x > best.p.x and ss.p.x < _bmax.x - 25.0:
				best = ss
		_player.global_position = Vector3(best.p.x, 0.6, best.p.y)
		_player._pivot.rotation.y = -PI / 2
	if _debug.get("--pose") == "traffic":
		# Debug view: stand on the sidewalk beside a moving car, camera on it.
		var cars_t := get_tree().get_nodes_in_group("traffic")
		if not cars_t.is_empty():
			var tc: Node3D = cars_t[0]
			var hw: float = tc.half_width
			var e: Array = tc._seg_ends()
			var fwd: Vector2 = (e[1] - e[0]).normalized()
			var right := Vector2(-fwd.y, fwd.x)
			for held in cars_t:
				held.set_physics_process(false)  # hold still for the screenshot
			var pp: Vector2 = e[0] + fwd * (tc._t + 9.0) + right * (hw + 1.2)
			_player.global_position = Vector3(pp.x, 0.6, pp.y)
			var look := tc.global_position - _player.global_position
			_player._pivot.rotation.y = atan2(-look.x, -look.z) + 0.25
	if _debug.has("--autotest"):
		_autotest()
	if _debug.get("--pose") == "cards" and placed.has("cards"):
		GameState.add_cash(410)
		GameState.add_heat(30)
		var ts: Vector2 = placed.cards.get_meta("to_street")
		var tp: Vector3 = placed.cards.global_position
		var along := Vector3(-ts.y, 0, ts.x)
		_player.global_position = tp + Vector3(ts.x, 0, ts.y) * 1.2 + along * 1.6 + Vector3(0, 0.5, 0)
		# Camera behind the player, turned so the table sits left of the player on screen.
		var look := tp - _player.global_position
		_player._pivot.rotation.y = atan2(-look.x, -look.z) - 0.55
		await get_tree().create_timer(0.3).timeout
		placed.cards.use(_player)
		await get_tree().create_timer(0.8).timeout
		if _debug.has("--screenshot"):
			get_viewport().get_texture().get_image().save_png(_debug["--screenshot"])
			get_tree().quit()

var _placed := {}

func _spawn_traffic(count: int) -> void:
	# Cars start spread over the longest streets near the player, away from each other.
	var paths := traffic_paths.duplicate()
	paths.sort_custom(func(a, b): return _path_len(a.pts) > _path_len(b.pts))
	paths = paths.slice(0, 12)
	var n := 0
	for i in count:
		if paths.is_empty():
			break
		var tp: Dictionary = paths[i % paths.size()]
		var pts: PackedVector2Array = tp.pts
		var area := Rect2(_bmin, _bmax - _bmin).grow(5.0)
		var seg := randi() % (pts.size() - 1)
		for tries in 20:
			if area.has_point(pts[seg]):
				break
			seg = randi() % (pts.size() - 1)
		var car := TrafficCar.new()
		car.player = _player
		car.bounds = area
		car.network = traffic_paths
		_city.add_child(car)
		car.start(pts, tp.w * 0.5, seg, 1 if i % 2 == 0 else -1)
		n += 1
	print("TRAFFIC cars=%d paths=%d" % [n, traffic_paths.size()])

func _path_len(pts: PackedVector2Array) -> float:
	var d := 0.0
	for i in pts.size() - 1:
		d += pts[i].distance_to(pts[i + 1])
	return d

func _start_ambience() -> void:
	var s: AudioStream = Art.res(Art.SFX + "ambience.ogg")
	if s == null:
		return
	if s is AudioStreamOggVorbis:
		(s as AudioStreamOggVorbis).loop = true
	var p := AudioStreamPlayer.new()
	p.stream = s
	p.volume_db = -16.0
	p.name = "Ambience"
	add_child(p)
	p.play()

func _process_cops() -> void:
	var want: int = [0, 0, 2, 4][GameState.heat_level()]
	var cops := get_tree().get_nodes_in_group("cops")
	if cops.size() > want:
		cops.sort_custom(func(a, b): return a.global_position.distance_to(_player.global_position) > b.global_position.distance_to(_player.global_position))
		for i in cops.size() - want:
			cops[i].queue_free()
	elif cops.size() < want and not street_samples.is_empty():
		var pp := Vector2(_player.global_position.x, _player.global_position.z)
		var spot = _cop_spot_in(pp, _player.global_position, street_samples)
		if spot != null:
			var cop := Cop.new()
			cop.target = _player
			_city.add_child(cop)
			cop.global_position = Vector3(spot.x, 1.0, spot.y)
			GameState.toast.emit("Police on the block.")
			if _debug.has("--autotest"):
				print("cop spawn dist=%.1f" % spot.distance_to(pp))

func _cop_spot_in(pp: Vector2, player_pos: Vector3, samples: Array) -> Variant:
	# Filter by distance once instead of guessing random samples: only a few
	# percent of the street points sit in the ring, so repeated draws could
	# miss it for seconds. Prefer points with a clear line of sight, then any
	# open point in the 18-70 m ring, then the nearest open point beyond 18 m.
	var ring: Array = []
	var visible: Array = []
	var nearest = null
	var nearest_d := INF
	for s in samples:
		var p: Vector2 = s.p
		if not _is_open(p):
			continue
		var d: float = p.distance_to(pp)
		if d > 18.0 and d < 70.0:
			ring.append(p)
			if _can_see(p, player_pos):
				visible.append(p)
		elif d > 18.0 and d < nearest_d:
			nearest = p
			nearest_d = d
	if not visible.is_empty():
		return visible[randi() % visible.size()]
	if not ring.is_empty():
		return ring[randi() % ring.size()]
	return nearest

func _can_see(from: Vector2, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(Vector3(from.x, 1.5, from.y), to + Vector3(0, 0.5, 0))
	q.exclude = [_player.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()

var _cop_t := 0.0
func _physics_process(delta: float) -> void:
	_cop_t += delta
	if _cop_t > 1.0:
		_cop_t = 0.0
		_process_cops()

var _failures: Array[String] = []

func _check(ok: bool, what: String) -> void:
	# Autotest assertion: logged either way, counted when it fails.
	print("AUTOTEST %s %s" % ["PASS" if ok else "FAIL", what])
	if not ok:
		_failures.append(what)
		push_error("AUTOTEST FAIL " + what)

func _calm_down() -> void:
	GameState.heat = 0.0
	GameState.heat_changed.emit(0.0)
	for cop in get_tree().get_nodes_in_group("cops"):
		cop.queue_free()

func _finish_autotest() -> void:
	print("AUTOTEST %s: %d failure(s)" % ["FAILED" if _failures.size() > 0 else "PASSED", _failures.size()])
	if not _debug.has("--screenshot"):
		get_tree().quit(1 if _failures.size() > 0 else 0)

func _autotest() -> void:
	var p := _player
	var log := func(msg): print("AUTOTEST ", msg, " | cash=", GameState.cash, " heat=", snappedf(GameState.heat, 0.1))
	log.call("start")
	var tcars := get_tree().get_nodes_in_group("traffic")
	var t0 := tcars.map(func(c): return c.global_position)
	var turns0 := tcars.map(func(c): return c.path)
	for key in ["bodega", "cards", "fence"]:
		_check(_placed.has(key), "%s was placed" % key)
		if not _placed.has(key):
			_finish_autotest()
			return
		var n: Node3D = _placed[key]
		var xz := Vector2(n.global_position.x, n.global_position.z)
		log.call("placement %s open=%s free_dirs_1m=%d on_road=%s" % [key, _is_open(xz), _clearance(xz, 1.0), _on_road(xz, 0.0)])
		_check(_is_open(xz) and not _on_road(xz, 0.0), "%s sits on open sidewalk" % key)
	_check(_placed.cars.size() >= 3, "at least 3 parked cars (got %d)" % _placed.cars.size())
	for car in _placed.cars.slice(0, 3):
		p.global_position = car.global_position + Vector3(0, 0.5, 0)
		await get_tree().create_timer(0.3).timeout
		var heat_before := GameState.heat
		car.use(p)
		log.call("car -> carrying '%s'" % p.carrying)
		_check(p.carrying != "", "breaking into a car gives an item")
		_check(GameState.heat > heat_before, "breaking into a car raises heat")
		p.global_position = _placed.fence.global_position + Vector3(0, 0.5, 0)
		await get_tree().create_timer(0.3).timeout
		log.call("fence prompt: " + _placed.fence.prompt(p))
		var cash_before := GameState.cash
		_placed.fence.use(p)
		log.call("sold")
		_check(p.carrying == "" and GameState.cash > cash_before, "the fence buys the item")
	_calm_down()
	p.global_position = _placed.cards.global_position + Vector3(0, 0.5, 0)
	await get_tree().create_timer(0.3).timeout
	var cash_cards := GameState.cash
	_placed.cards.use(p)
	hud._t = 0.0
	hud.resolve_timing()
	log.call("card game (timing at start, should miss)")
	_check(GameState.cash == cash_cards and not p.frozen, "a missed card game pays nothing and frees the player")
	await get_tree().create_timer(3.2).timeout
	GameState.heat = 0.0
	cash_cards = GameState.cash
	_placed.cards.use(p)
	# Force the needle into the zone.
	var target_x: float = hud._zone.position.x + hud._perfect.position.x + 6
	var best_t := 0.0
	for i in 2000:
		hud._t = i * 0.001
		if absf(hud.needle_x() - target_x) < 3.0:
			best_t = hud._t
			break
	hud._t = best_t
	hud.resolve_timing()
	log.call("card game (forced perfect)")
	_check(GameState.cash == cash_cards + 90, "a perfect card game pays $90")
	GameState.add_heat(60)
	# #16: spawn points are filtered by distance, so the first director tick
	# should bring a cop. Allow 1.5 s for the tick, but no longer.
	var waited := 0.0
	while get_tree().get_nodes_in_group("cops").is_empty() and waited < 1.5:
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	log.call("after %.1fs, heat level %d, cops %d" % [waited, GameState.heat_level(), get_tree().get_nodes_in_group("cops").size()])
	_check(get_tree().get_nodes_in_group("cops").size() > 0, "cops come within 1.5 s when heat is above 50")
	# Clear the chase first, so a bust can't change the cash checks below.
	_calm_down()
	GameState.add_cash(600 - GameState.cash if GameState.cash < 600 else 0)
	p.global_position = _placed.bodega.global_position + Vector3(0, 0.5, 0)
	await get_tree().create_timer(0.3).timeout
	log.call("bodega prompt: " + _placed.bodega.prompt(p))
	var cash_buy := GameState.cash
	_placed.bodega.use(p)
	log.call("bought bodega, owned=%s" % _placed.bodega.owned)
	_check(_placed.bodega.owned and GameState.cash == cash_buy - _placed.bodega.price, "buying the bodega costs its price")
	await get_tree().create_timer(11.0).timeout
	log.call("bodega register $%d" % _placed.bodega.register)
	_check(_placed.bodega.register > 0, "the bodega register fills over time")
	var cash_collect := GameState.cash
	var takings: int = _placed.bodega.register
	_placed.bodega.use(p)
	log.call("collected")
	_check(GameState.cash == cash_collect + takings and _placed.bodega.register == 0, "collecting moves the register into cash")
	var moved := []
	var changed := 0
	for i in tcars.size():
		moved.append(snappedf(tcars[i].global_position.distance_to(t0[i]), 0.1))
		if tcars[i].path != turns0[i]:
			changed += 1
	log.call("traffic moved %s, %d cars took another street" % [str(moved), changed])
	_check(tcars.is_empty() or moved.any(func(d): return d > 5.0), "traffic drives")
	GameState.add_cash(GameState.GOAL_CASH)
	log.call("goal_done=%s" % GameState.goal_done)
	_check(GameState.goal_done, "owning a business with $%d reaches the goal" % GameState.GOAL_CASH)
	_finish_autotest()

# Debug switches (--autotest, --pose=..., --screenshot=..., SIGNPROBE), read once in
# _ready. Empty in release builds, so exported games ignore them.
var _debug := {}

func _read_debug_switches() -> void:
	if not OS.is_debug_build():
		return
	for a in OS.get_cmdline_user_args():
		_debug[a.get_slice("=", 0)] = a.get_slice("=", 1) if "=" in a else true
	if OS.has_environment("SIGNPROBE"):
		_debug["SIGNPROBE"] = OS.get_environment("SIGNPROBE")
	set_process(_debug.has("--screenshot"))

# Debug helper: `godot --path . -- --screenshot=out.png` saves a frame and quits.
var _shot_frames := 0
func _process(_delta: float) -> void:
	if _debug.has("--screenshot"):
		_shot_frames += 1
		if _shot_frames == 160:
			get_viewport().get_texture().get_image().save_png(_debug["--screenshot"])
			get_tree().quit()

const SHOP_NAMES := ["DELI", "LAUNDROMAT", "NAIL SALON", "99c STORE", "CHECK CASHING", "PIZZA",
	"TAILOR", "LIQUORS", "PHARMACY", "HARDWARE", "BARBER", "DUMPLINGS", "CHINESE FOOD",
	"BAGELS", "CELL PHONES", "LOCKSMITH", "TATTOO", "DRY CLEANING", "BAKERY", "RECORDS",
	"THRIFT", "FISH MARKET", "BOTANICA", "DISCOUNT", "CANDY & NUTS", "TAQUERIA", "OPTICAL",
	"SHOE REPAIR", "WINES", "COFFEE SHOP", "TRAVEL AGENCY", "FURNITURE", "PAWN", "GROCERY"]

func _add_shop_signs() -> void:
	# Real names on the painted sign bands of street-facing storefronts. The facade shader
	# splits ground floors into 6 m fronts along the same world-space axis used here.
	var holder := Node3D.new()
	holder.name = "ShopSigns"
	_city.add_child(holder)
	var avoid: Array = []
	for n in _city.get_children():
		if n is Interactable:
			avoid.append(Vector2(n.global_position.x, n.global_position.z))
	var font := Art.display_font()
	var count := 0
	for e in shop_edges:
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		var n2: Vector2 = e[2]
		var mid := (a + b) * 0.5
		var faces_street := false
		for d in [4.0, 6.0, 8.0, 10.0, 12.0]:
			if _on_road(mid + n2 * d, 0.5):
				faces_street = true
				break
		if not faces_street:
			continue
		var t := Vector2(-n2.y, n2.x)
		var ua := a.dot(t)
		var ub := b.dot(t)
		if absf(ub - ua) < 0.01:
			continue
		var lo := minf(ua, ub)
		var hi := maxf(ua, ub)
		for k in range(int(ceil(lo / 6.0)), int(floor(hi / 6.0))):
			var uc := (k + 0.5) * 6.0
			var p := a + (b - a) * ((uc - ua) / (ub - ua))
			var h := absi(hash(Vector2i(k, int(p.x * 3.0 + p.y * 7.0))))
			if h % 10 < 1:
				continue  # a few fronts stay blank
			var near := false
			for q in avoid:
				if q.distance_to(p) < 5.0:
					near = true
					break
			if near:
				continue
			var l := Label3D.new()
			l.text = SHOP_NAMES[h % SHOP_NAMES.size()]
			if font:
				l.font = font
			l.font_size = 96
			# Fill ~60% of the band height; long names shrink to fit the 6 m front.
			l.pixel_size = 0.0072 * minf(1.0, 11.0 / float(l.text.length()))
			l.modulate = Color(0.97, 0.94, 0.84)
			# Dark outline keeps the lettering readable on light bands (mustard, cream).
			l.outline_size = 14
			l.outline_modulate = Color(0.06, 0.05, 0.04)
			l.double_sided = false
			l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(l)
			l.global_position = Vector3(p.x, 2.84, p.y) + Vector3(n2.x, 0, n2.y) * 0.05
			l.rotation.y = atan2(n2.x, n2.y)
			count += 1
	if _debug.has("SIGNPROBE") and holder.get_child_count() > 0:
		var lab: Label3D = holder.get_child(int(_debug["SIGNPROBE"]) % holder.get_child_count())
		var nn := lab.global_transform.basis.z
		_player.global_position = lab.global_position + nn * 9.0 + Vector3(0, -2.5, 0)
		_player._pivot.rotation.y = atan2(nn.x, nn.z)
	print("SHOP_SIGNS placed=%d edges=%d" % [count, shop_edges.size()])
