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
const DOWNLOAD_TIMEOUT := 90.0  # seconds; above the 60 s the query gives the server, so a stalled connection ends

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
var _saving := false  # off for the autotest and screenshot poses, which need a clean run
var _saved_businesses := {}  # "bodega"/"laundromat" -> state from the save, applied once placed
var _saved_item := ""  # goods the player was carrying when the run was saved
var _rng := RandomNumberGenerator.new()  # seeded by the run: spawn point and placement

const CarTarget := preload("res://scripts/car_target.gd")
const Fence := preload("res://scripts/fence.gd")
const CardTable := preload("res://scripts/card_table.gd")
const DiceGame := preload("res://scripts/dice_game.gd")
const Business := preload("res://scripts/business.gd")
const HUD := preload("res://scripts/hud.gd")
const MapData := preload("res://scripts/map_data.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const CityBuilder := preload("res://scripts/city_builder.gd")
const Placement := preload("res://scripts/placement.gd")
const Signs := preload("res://scripts/signs.gd")
const CopDirector := preload("res://scripts/cop_director.gd")
const DebugTools := preload("res://scripts/debug_tools.gd")
const PauseMenu := preload("res://scripts/pause_menu.gd")
const Waypoint := preload("res://scripts/waypoint.gd")
const Results := preload("res://scripts/results.gd")
const Settings := preload("res://scripts/settings.gd")
const SaveGame := preload("res://scripts/save_game.gd")
const AUTOSAVE_SECS := 30.0
const BUSINESSES := ["bodega", "laundromat"]  # keys in _placed and in the save
const UI_BASE := Vector2(1600, 900)  # the window size the HUD and menus are laid out for

func _ready() -> void:
	get_window().size_changed.connect(_fit_ui)
	_fit_ui()
	var switches := DebugTools.read_switches()
	_saving = not (switches.has("--autotest") or switches.has("--pose") or switches.has("--screenshot"))
	if switches.has("--continue-check"):
		DebugTools.begin_continue_check()  # saves to a scratch file, never the player's
	_start_run()
	var we := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we and Art.apply_sky(we.environment):
		print("ART sky=hdri")
	Settings.load_file()
	hud = HUD.new()
	add_child(hud)
	add_child(PauseMenu.new())
	var results := Results.new()
	results.record = _saving and not switches.has("--continue-check")
	add_child(results)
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

## How much to enlarge the 2D UI for a window: 1 up to the base size, then in step
## with the window, so text keeps its share of a big or fullscreen window. Never
## shrinks below the base layout, where small windows would make it unreadable.
static func ui_scale(window_size: Vector2i) -> float:
	return maxf(1.0, minf(window_size.x / UI_BASE.x, window_size.y / UI_BASE.y))

func _fit_ui() -> void:
	get_window().content_scale_factor = ui_scale(get_window().size)

## Continues the saved run if there is one, otherwise starts a new one. Either way
## the run's seed drives placement (through _rng only, so nothing else that draws
## random numbers can move things), and a continued run finds the bodega where it was.
func _start_run() -> void:
	randomize()
	var data := SaveGame.read() if _saving else {}
	if data.is_empty():
		GameState.reset()
		GameState.run_seed = randi()
	else:
		GameState.load_save(data)
		_saved_businesses = saved_businesses(data)
		_saved_item = saved_item(data)
		print("RUN continued seed=%d cash=%d" % [GameState.run_seed, GameState.cash])
	_rng.seed = GameState.run_seed
	if _saving:
		var t := Timer.new()
		t.wait_time = AUTOSAVE_SECS
		t.autostart = true
		t.timeout.connect(save_run)
		add_child(t)

## Writes the run to disk. Does nothing until the gameplay objects exist.
func save_run() -> void:
	if not _saving or not _placed.has("bodega"):
		return
	var data := GameState.to_save()
	var businesses := {}
	for key in BUSINESSES:
		if _placed.has(key):
			businesses[key] = {"owned": _placed[key].owned, "register": _placed[key].register}
	data["businesses"] = businesses
	data["carrying"] = _player.carrying
	if not SaveGame.write(data):
		push_warning("Could not save the run to %s" % SaveGame.path)

## Each business's saved state ({"owned", "register"}) by key. Saves from before
## the laundromat kept only the bodega, under "bodega"; they still load.
static func saved_businesses(d: Dictionary) -> Dictionary:
	var src = d.get("businesses")
	if typeof(src) != TYPE_DICTIONARY:
		src = {"bodega": d.get("bodega")}
	var out := {}
	for key in BUSINESSES:
		if typeof(src.get(key)) == TYPE_DICTIONARY:
			out[key] = src[key]
	return out

## The goods the player carried in a save, or "" if none or not something the fence buys.
static func saved_item(d: Dictionary) -> String:
	var item = d.get("carrying")
	return item if typeof(item) == TYPE_STRING and Fence.PRICES.has(item) else ""

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_run()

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
	req.timeout = DOWNLOAD_TIMEOUT
	add_child(req)
	req.request_completed.connect(_on_downloaded.bind(req))
	var err := req.request(OVERPASS_URL, ["Content-Type: application/x-www-form-urlencoded"],
		HTTPClient.METHOD_POST, "data=" + q.uri_encode())
	if err != OK:
		req.queue_free()
		_download_failed("could not start, error %d" % err)

func _on_downloaded(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, req: HTTPRequest) -> void:
	req.queue_free()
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
	_map_failed("download failed: " + why)

## Logs why the map is missing, and ends a headless check run at once instead of
## leaving it on the loading screen until CI's timeout.
func _map_failed(why: String) -> void:
	push_error("Map not loaded: " + why)
	if _debug_tools:
		_debug_tools.map_failed(why)

func _unhandled_key_input(event: InputEvent) -> void:
	if _can_retry and event.pressed and not event.echo and event.keycode == KEY_R:
		_can_retry = false
		_loading_label.text = "Downloading Lower East Side map data from OpenStreetMap..."
		_download()

func build_city(text: String) -> void:
	var data = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY or not data.has("elements"):
		_loading_label.text = "Map data was not valid OSM JSON."
		_map_failed("map data was not valid OSM JSON")
		return
	_builder = CityBuilder.new()
	_builder.build(data, _city)
	_places = Placement.new(get_world_3d(), _builder.roads, _builder.street_samples, _rng)
	_cops.places = _places
	_place_player(_builder.spawn_candidates)

	_loading_label.visible = false
	hud.set_info("Lower East Side, NYC. Goal: own a business and bank $%d.\n{controls}\nMap data (c) OpenStreetMap contributors. Character: GDQuest Open 3D Mannequin (CC-BY 4.0)" % GameState.GOAL_CASH)
	_spawn_gameplay.call_deferred()
	var stats: Dictionary = _builder.stats
	print("CITY_BUILT buildings=%d roads=%d skipped=%d" % [stats.buildings, stats.roads, stats.skipped])

func _place_player(candidates: Array[Vector2]) -> void:
	# Random street point near the middle of the map, so runs differ.
	var near := candidates.filter(func(p): return p.length() < 90.0)
	if near.is_empty():
		near = candidates
	var best: Vector2 = near[_rng.randi() % near.size()] if not near.is_empty() else Vector2.ZERO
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
		best = options[_rng.randi() % options.size()]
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
	if _saved_item != "":
		_player.carry(_saved_item)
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
	# Placed last, so the places drawn before it stay where a run's seed put them
	# in saves from before the laundromat existed.
	var l = _places.pick(30, 160, used, 25, 0.5, 3)
	if l:
		var laundromat := Business.new()
		laundromat.business_name = "LAUNDROMAT"
		laundromat.price = 1500
		laundromat.income = 40
		laundromat.register_cap = 600
		laundromat.front_title = "LAUNDROMAT"
		laundromat.awning = Color(0.2, 0.45, 0.75)
		laundromat.board = Color(0.08, 0.18, 0.38)
		laundromat.stand = false
		_place(laundromat, l[1], l[3])
		placed["laundromat"] = laundromat
	# Street dice comes after the laundromat for the same reason. It wants open
	# sidewalk around it like the card table, and its own corner of the block.
	var dz = _places.pick(20, 90, used, 25, 2.0, 6)
	if dz:
		var dice := DiceGame.new()
		_place(dice, dz[1], dz[3])
		placed["dice"] = dice
	for key in BUSINESSES:
		if placed.has(key) and _saved_businesses.has(key):
			var st: Dictionary = _saved_businesses[key]
			placed[key].restore(st.get("owned") == true, SaveGame.num(st, "register"))
	print("GAMEPLAY_SPAWNED bodega=%s laundromat=%s cards=%s dice=%s fence=%s cars=%d" % [placed.has("bodega"), placed.has("laundromat"), placed.has("cards"), placed.has("dice"), placed.has("fence"), cars.size()])
	_placed = placed
	var waypoint := Waypoint.new()
	waypoint.player = _player
	waypoint.places = placed
	hud.add_child(waypoint)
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
