extends Node3D
## Builds a grey-box Lower East Side from OpenStreetMap data, then places the
## player, the gameplay objects, signs and traffic.
## Data order: res://data/les.json (bundled) -> user://les_cache.json -> live
## download from the Overpass API (saved to the cache for next time).
##
## The work is split across:
##   city_builder.gd  OSM data -> meshes, plus street data for gameplay
##   road_grid.gd     street segments with a lookup grid
##   placement.gd     curbside and parking spots, open-ground checks
##   signs.gd         street-corner and shop signs
##   cop_director.gd  cops on foot, by heat level
##   debug_tools.gd   autotest, screenshot poses (debug builds only)

const OVERPASS_URL := "https://overpass-api.de/api/interpreter"
const BUNDLED_PATH := "res://data/les.json"
const CACHE_PATH := "user://les_cache.json"

@onready var _city: Node3D = $City
@onready var _loading_label: Label = $UI/HUD  # status text while the map loads
@onready var _player: CharacterBody3D = $Player

var hud
var _builder  # city_builder.gd, once the map is built
var _places  # placement.gd, once the map is built
var _cops: Node  # cop_director.gd
var _debug_tools: Node  # debug_tools.gd, only when debug switches are given
var _spawn_xz := Vector2.ZERO
var _placed := {}
var _can_retry := false

const CarTarget := preload("res://scripts/car_target.gd")
const Fence := preload("res://scripts/fence.gd")
const CardTable := preload("res://scripts/card_table.gd")
const Business := preload("res://scripts/business.gd")
const HUD := preload("res://scripts/hud.gd")
const MapData := preload("res://scripts/map_data.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const CityBuilder := preload("res://scripts/city_builder.gd")
const Placement := preload("res://scripts/placement.gd")
const Signs := preload("res://scripts/signs.gd")
const CopDirector := preload("res://scripts/cop_director.gd")
const DebugTools := preload("res://scripts/debug_tools.gd")

func _ready() -> void:
	var switches := DebugTools.read_switches()
	randomize()
	var we := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we and Art.apply_sky(we.environment):
		print("ART sky=hdri")
	hud = HUD.new()
	add_child(hud)
	if not switches.is_empty():
		_debug_tools = DebugTools.new()
		_debug_tools.switches = switches
		_debug_tools.player = _player
		_debug_tools.hud = hud
		add_child(_debug_tools)
	_cops = CopDirector.new()
	_cops.player = _player
	_cops.city = _city
	_cops.verbose = switches.has("--autotest")
	add_child(_cops)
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
	var bb: Dictionary = CityBuilder.BBOX
	var b := "(%f,%f,%f,%f)" % [bb.south, bb.west, bb.north, bb.east]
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

func _download_failed(why: String) -> void:
	_loading_label.text = "Map download failed (%s). Check your connection and press R to try again." % why
	_can_retry = true

func _unhandled_key_input(event: InputEvent) -> void:
	if _can_retry and event.pressed and not event.echo and event.keycode == KEY_R:
		_can_retry = false
		_loading_label.text = "Downloading Lower East Side map data from OpenStreetMap..."
		_download()

func build_city(text: String) -> void:
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY or not data.has("elements"):
		_loading_label.text = "Map data was not valid OSM JSON."
		return
	_builder = CityBuilder.new()
	_builder.build(data, _city)
	_places = Placement.new(get_world_3d(), _builder.roads, _builder.street_samples)
	_cops.places = _places
	_place_player(_builder.spawn_candidates)

	_loading_label.visible = false
	hud.set_info("Lower East Side, NYC. Goal: own a business and bank $%d.\nWASD move, Shift sprint, Space jump, E use, mouse look, Esc frees mouse\nMap data (c) OpenStreetMap contributors. Character: GDQuest Open 3D Mannequin (CC-BY 4.0)" % GameState.GOAL_CASH)
	_spawn_gameplay.call_deferred()
	var stats: Dictionary = _builder.stats
	print("CITY_BUILT buildings=%d roads=%d skipped=%d" % [stats.buildings, stats.roads, stats.skipped])

func _place_player(candidates: Array[Vector2]) -> void:
	# Random street point near the middle of the map, so runs differ.
	var near := candidates.filter(func(p): return p.length() < 90.0)
	if near.is_empty():
		near = candidates
	var best: Vector2 = near[randi() % near.size()] if not near.is_empty() else Vector2.ZERO
	_player.global_position = Vector3(best.x, 2.0, best.y)
	_spawn_xz = best

# ---------------------------------------------------------------- gameplay

func _place(node: Node3D, p: Vector2, to_street := Vector2.ZERO) -> void:
	_city.add_child(node)
	node.global_position = Vector3(p.x, 0.0, p.y)
	node.set_meta("to_street", to_street)
	if to_street != Vector2.ZERO:
		# Face the street (+Z of the node points at the road).
		node.rotation.y = atan2(to_street.x, to_street.y)

func _snap_spawn_to_sidewalk() -> void:
	var options := []
	for s in _builder.street_samples:
		var d: float = s.p.distance_to(_spawn_xz)
		if d > 40.0:
			continue
		for side in [1.0, -1.0]:
			var r = _places.curb_spot(s, side, 2.2)
			if r != null and _places.clearance(r[0], 1.2) >= 6:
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
		for sp in _builder.sign_spots:
			var dd: float = sp.p.distance_to(_spawn_xz)
			if dd < cd:
				cd = dd
				corner = sp.p
		if corner != null and along.dot(corner - _spawn_xz) < 0.0:
			along = -along
		var f := (along * 0.85 + ts * 0.5).normalized()
		_player.face_yaw(atan2(-f.x, -f.y))

func _spawn_gameplay() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	_snap_spawn_to_sidewalk()
	_places.origin = _spawn_xz
	var used: Array = [_spawn_xz]
	var placed := {}
	Signs.add_street_signs(_city, _places, _builder.sign_spots)
	# Storefronts sit against the building line; the card table needs open sidewalk around it.
	var b = _places.pick(15, 80, used, 15, 0.5, 3)
	if b:
		var biz := Business.new()
		_place(biz, b[1], b[3])
		placed["bodega"] = biz
	var c = _places.pick(10, 70, used, 15, 2.0, 6)
	if c:
		var table := CardTable.new()
		_place(table, c[1], c[3])
		placed["cards"] = table
	var f = _places.pick(70, 180, used, 20, 0.5, 3)
	if f:
		var fence := Fence.new()
		_place(fence, f[1], f[3])
		placed["fence"] = fence
	var cars := []
	for i in 10:
		var side := 1.0 if i % 2 == 0 else -1.0
		var k = _places.pick_parking(15, 220, used, 22, side)
		if k == null:
			continue
		var car := CarTarget.new()
		_place(car, k[0])
		car.rotation.y = -atan2(k[1].y, k[1].x) + PI / 2  # length along the street
		cars.append(car)
	placed["cars"] = cars
	print("GAMEPLAY_SPAWNED bodega=%s cards=%s fence=%s cars=%d" % [placed.has("bodega"), placed.has("cards"), placed.has("fence"), cars.size()])
	_placed = placed
	var shop_signs := Signs.add_shop_signs(_city, _builder.roads, _builder.shop_edges)
	if _debug_tools:
		_debug_tools.probe_sign(shop_signs)
	_spawn_traffic(8)
	_start_ambience()
	if _debug_tools:
		_debug_tools.after_spawn(placed, _builder.street_samples, _builder.bmax, _places)

func _spawn_traffic(count: int) -> void:
	# Cars start spread over the longest streets near the player, away from each other.
	var traffic_paths: Array = _builder.traffic_paths
	var paths := traffic_paths.duplicate()
	paths.sort_custom(func(a, b): return _path_len(a.pts) > _path_len(b.pts))
	paths = paths.slice(0, 12)
	var area := Rect2(_builder.bmin, _builder.bmax - _builder.bmin).grow(5.0)
	var n := 0
	for i in count:
		if paths.is_empty():
			break
		var tp: Dictionary = paths[i % paths.size()]
		var pts: PackedVector2Array = tp.pts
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
