extends Node3D
## Builds a grey-box Lower East Side from OpenStreetMap data, then places the
## player, the gameplay objects, signs and traffic.
## Data order: res://data/les.json (bundled) -> user://les_cache_<area>.json -> live
## download from the Overpass API (saved to the cache for next time).
##
## The work is split across:
##   city_builder.gd  OSM data -> meshes, plus street data for gameplay
##   road_grid.gd     street segments with a lookup grid
##   placement.gd     curbside and parking spots, open-ground checks
##   signs.gd         street-corner and shop signs
##   world/tiles.gd   how much detail each tile of the city has, by where the player is
##   cop_director.gd  cops on foot by heat level, and the patrol car
##   vehicles/        driving: drivable_car.gd, car_camera.gd, enter_exit.gd
##   jobs/           contacts (contact.gd) and the job runner (job_runner.gd);
##                    catalog/ holds the contacts and jobs as data
##   world/world_data.gd  the baked layout: where every place, tag gate and turf zone is
##                    (data/places.json, data/zones.json); drawn live only if it isn't there
##   world/zones.gd   turf zones from the city blocks; world/turf.gd who holds them,
##                    and the rival crew's corner guys; world/pushes.gd the crew's pushes
##                    on your zones and the protection points they pay into
##   ui/              the map screen and the minimap (map_view.gd draws both), the ledger,
##                    and the title screen the game opens on (title_screen.gd)
##   world/regulars.gd  the people on the stoops (regular.gd), their lines in catalog/street_talk.gd
##   world/solid.gd  what stops the player at the spots, and lets them out of it
##   world/hydrants.gd  open hydrants on hot days, and Curtis Boone's two; world/spray.gd the water
##   creator/         the character creator a new run starts in (creator.gd)
##   debug/           autotest, screenshot poses (debug builds only)
## and one script per hustle, business and piece of street life; the README lists them.

const Leave := preload("res://scripts/leave.gd")
const ShopRules := preload("res://scripts/catalog/shop_rules.gd")
const Houses := preload("res://scripts/world/houses.gd")
const BusinessCatalog := preload("res://scripts/catalog/businesses.gd")
const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const Creator := preload("res://scripts/creator/creator.gd")
const Look := preload("res://scripts/look.gd")
const TurfAreas := preload("res://scripts/catalog/turf_areas.gd")
const WindowIcon := preload("res://scripts/window_icon.gd")
const World := preload("res://scripts/world/world.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const Zones := preload("res://scripts/world/zones.gd")
const Turf := preload("res://scripts/world/turf.gd")
const Outline := preload("res://scripts/world/outline.gd")
const Tiles := preload("res://scripts/world/tiles.gd")
const StreetTrim := preload("res://scripts/world/street_trim.gd")
const Player := preload("res://scripts/player.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const Pushes := preload("res://scripts/world/pushes.gd")
const Upkeep := preload("res://scripts/world/upkeep.gd")
const OVERPASS_URL := "https://overpass-api.de/api/interpreter"
const BUNDLED_PATH := "res://data/les.json"
const CACHE_PATH := "user://les_cache_%s.json"  # cache_path() fills in the area
const DOWNLOAD_TIMEOUT := 90.0  # seconds; above the 60 s the query gives the server, so a stalled connection ends

@onready var _city: Node3D = $City
@onready var _loading_label: Label = $UI/HUD  # status text while the map loads
@onready var _player: CharacterBody3D = $Player

var hud
var _builder  # city_builder.gd, once the map is built
var regulars: Node3D  # world/regulars.gd: the people on the stoops
var hydrants: Node3D  # world/hydrants.gd: the open one, and Curtis Boone's
var knocks: Node3D  # world/knocks.gd: what cars knock over
var dressing: Node3D  # world/dressing.gd: parked cars, trash, awnings
var _places  # placement.gd, once the map is built
var _cops: Node  # cop_director.gd
var turf: Node  # world/turf.gd, once the map is built
var pushes: Node  # world/pushes.gd: pushes on your zones and their protection points, once gameplay is spawned
var jobs: Node  # jobs/job_runner.gd: the job on, once gameplay is spawned
var _debug_tools: Node  # debug_tools.gd, only when debug switches are given
## Where everything went this run, for debug/bake.gd and the autotest: place id ->
## {xz, to_street, dir} (world_data.gd's place()), and the tag gates' {stand, n, w}.
var layout := {}
var tag_gates: Array = []
var live_layout := false  # --unbaked or --world-seed: draw the layout from the map, not the baked files
var _spawn_xz := Vector2.ZERO
var _placed := {}
var _own_fronts := []  # the storefronts behind the player's businesses and the pawn shop
var _houses := []  # the front doors between the shops (houses.gd)
var _shop_fronts := []  # every shop sign in the city as data (signs.gd), for a job at a shop front
var _tiles: Node  # world/tiles.gd, once gameplay is spawned
## For the STARTUP line: when the launch started, when the turf zones were in, when reading the
## map started, when it was parsed and when the city stood.
var _startup: Array[int] = [0, 0, 0, 0, 0]
var _job_spawns: RefCounted  # jobs/job_spawns.gd, kept here: the runner holds only its method
var _can_retry := false
var _saving := false  # off for the autotest and screenshot poses, which need a clean run
var _saved_businesses := {}  # "bodega"/"laundromat" -> state from the save, applied once placed
var _saved_item := ""  # goods the player was carrying when the run was saved
var _seed_switch := -1  # --seed=N: a new run's seed (weather, alarms, the fence's item), to replay a failure (#96)
var _saved_cars := {}  # car index -> seconds until it can be broken into again (#83)
var _start_rng: RandomNumberGenerator  # the "start" place's own generator (world.gd)
var _heat_switch := -1.0  # weather.gd's `forced_heat`, the same way
var _rain_switch := -1.0  # weather.gd's `forced`: below 0 follows the shower schedule
var title: CanvasLayer  # ui/title_screen.gd while the game is on the title, else null
var _has_save := false  # the run was continued from a save (the title offers Continue)
var _autosave: Timer
var _notice_unseen := false  # the save says the player hasn't seen the conversion notice yet
var _zones := Zones.new()  # the baked turf zones; empty when they can't be used
var _save_failed := false  # the last save didn't work, and the player has been told
var creator: CanvasLayer  # creator/creator.gd while a character is being made, else null
var _frozen := {}  # node -> its process_mode, for what the title or the creator holds still
var _hidden_titles: Array[Label3D] = []  # the floating titles the title screen hides
var _info := ""  # the goal and the controls, for the pause menu

const CarTarget := preload("res://scripts/car_target.gd")
const Fence := preload("res://scripts/fence.gd")
const CardTable := preload("res://scripts/card_table.gd")
const StreetDice := preload("res://scripts/street_dice.gd")
const Business := preload("res://scripts/business.gd")
const SafeSpot := preload("res://scripts/world/safe_spot.gd")
const Courier := preload("res://scripts/courier.gd")
const Contact := preload("res://scripts/jobs/contact.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")
const JobRunner := preload("res://scripts/jobs/job_runner.gd")
const JobSpawns := preload("res://scripts/jobs/job_spawns.gd")
const Garage := preload("res://scripts/world/garage.gd")
const Graffiti := preload("res://scripts/graffiti.gd")
const HUD := preload("res://scripts/hud.gd")
const KeyBindings := preload("res://scripts/key_bindings.gd")
const MapData := preload("res://scripts/map_data.gd")
const TrafficCar := preload("res://scripts/traffic_car.gd")
const PatrolCar := preload("res://scripts/patrol_car.gd")
const Pedestrian := preload("res://scripts/pedestrian.gd")
const Hydrants := preload("res://scripts/world/hydrants.gd")
const Regulars := preload("res://scripts/world/regulars.gd")
const Solid := preload("res://scripts/world/solid.gd")
const Crowd := preload("res://scripts/crowd.gd")
const StreetLights := preload("res://scripts/street_lights.gd")
const DayNight := preload("res://scripts/day_night.gd")
const Weather := preload("res://scripts/weather.gd")
const Pigeons := preload("res://scripts/pigeons.gd")
const DrivableCar := preload("res://scripts/vehicles/drivable_car.gd")
const PEDESTRIANS := 16  # one of each in Crowd.PEDESTRIANS
const CityBuilder := preload("res://scripts/city_builder.gd")
const Knocks := preload("res://scripts/world/knocks.gd")
const Doors := preload("res://scripts/world/doors.gd")
const Dressing := preload("res://scripts/world/dressing.gd")
const StreetGlow := preload("res://scripts/world/street_glow.gd")
const Placement := preload("res://scripts/placement.gd")
const Waterfront := preload("res://scripts/world/waterfront.gd")
const Signs := preload("res://scripts/signs.gd")
const CopDirector := preload("res://scripts/cop_director.gd")
const Switches := preload("res://scripts/switches.gd")
const DEBUG_TOOLS := "res://scripts/debug/debug_tools.gd"  # loaded only when a switch asks for it: a release build leaves scripts/debug out
const QuietRun := preload("res://scripts/quiet_run.gd")
const PauseMenu := preload("res://scripts/pause_menu.gd")
const Waypoint := preload("res://scripts/waypoint.gd")
const Minimap := preload("res://scripts/ui/minimap.gd")
const MapScreen := preload("res://scripts/ui/map_screen.gd")
const TitleScreen := preload("res://scripts/ui/title_screen.gd")
const FirstSteps := preload("res://scripts/ui/first_steps.gd")
const Moment := preload("res://scripts/ui/moment.gd")
const Results := preload("res://scripts/results.gd")
const ShopCatalog := preload("res://scripts/catalog/shops.gd")
const ShopDoor := preload("res://scripts/world/shop_door.gd")
const Settings := preload("res://scripts/settings.gd")
const Strings := preload("res://scripts/ui/strings.gd")
const SaveGame := preload("res://scripts/save_game.gd")
const AUTOSAVE_SECS := 30.0
const UI_BASE := Vector2(1600, 900)  # the window size the HUD and menus are laid out for

func _ready() -> void:
	var switches := Switches.read()
	QuietRun.engage(switches)  # tests, screenshots and benchmarks: muted, unfocused, off-screen
	get_window().size_changed.connect(_fit_ui)
	_fit_ui()
	_saving = saves_run(switches)
	_seed_switch = seed_switch(switches)
	live_layout = draws_live(switches)
	var world_seed := seed_switch(switches, "--world-seed")
	World.layout_seed = world_seed if world_seed >= 0 else World.SEED
	# --rain (or --rain=0.5) holds a shower; screenshot poses and benchmarks stay dry without it.
	if switches.has("--rain"):
		_rain_switch = 1.0 if switches["--rain"] is bool else clampf(float(switches["--rain"]), 0.0, 1.0)
	elif switches.has("--screenshot") or switches.has("--pose") or switches.has("--bench") or switches.has("--glare"):
		_rain_switch = 0.0
	if switches.has("--heat"):  # holds a hot day, with the same exception
		_heat_switch = 1.0
	elif _rain_switch >= 0.0:
		_heat_switch = 0.0
	if switches.has("--continue-check"):
		load(DEBUG_TOOLS).begin_continue_check()  # saves to a scratch file, never the player's
	var creating := GameState.start_mode == &"create"
	var on_title := not creating and shows_title(switches, GameState.start_mode)
	GameState.start_mode = &""
	GameState.on_title = on_title or creating
	# A screenshot pose shows only what it is for: milestones it reaches are recorded
	# without a banner, except on the pose that shows the banner.
	GameState.quiet_milestones = switches.has("--pose") and str(switches["--pose"]) != "milestone"
	_startup[0] = Time.get_ticks_msec()
	_load_zones()
	_startup[1] = Time.get_ticks_msec()
	_start_run(creating)
	Look.fetch(GameState.look)
	var we := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we and Art.apply_sky(we.environment):
		print("ART sky=hdri")
	Settings.load_file()
	KeyBindings.apply_saved()
	hud = HUD.new()
	add_child(hud)
	if SaveGame.locked:
		GameState.queued_toast = Strings.t("no_zones")
	if not GameState.on_title:
		_show_queued_toast()
	if on_title:
		hud.visible = false  # the HUD and the minimap wait until play starts
		_open_title()
	elif creating:
		hud.visible = false
		_make_creator()
	add_child(PauseMenu.new())
	var results := Results.new()
	results.record = _saving and not SaveGame.locked and not switches.has("--continue-check")
	add_child(results)
	if not switches.is_empty():
		_debug_tools = load(DEBUG_TOOLS).new()
		_debug_tools.switches = switches
		_debug_tools.player = _player
		_debug_tools.hud = hud
		add_child(_debug_tools)
	add_child(Crowd.new())  # starts reading everybody while the city is built
	_cops = CopDirector.new()
	_cops.player = _player
	_cops.city = _city
	_cops.verbose = switches.has("--autotest")
	_cops.pose = str(switches.get("--pose", ""))
	add_child(_cops)
	_startup[2] = Time.get_ticks_msec()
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

## Whether a run started with these debug switches reads and writes the player's save.
## Only a normal launch does, and --continue-check, which points SaveGame at a scratch
## file. Tests, screenshots, poses, --time, --rain and --bench never touch it (#63), and
## neither does a trial layout, whose places aren't where the save has them.
static func saves_run(switches: Dictionary) -> bool:
	return switches.has("--continue-check") or not (QuietRun.is_quiet_run(switches) or draws_live(switches))

## Whether these switches ask for the layout drawn from the map, as if nothing were baked.
static func draws_live(switches: Dictionary) -> bool:
	return switches.has("--unbaked") or switches.has("--world-seed")

## Whether a launch opens on the title screen: a plain launch does. The autotest, the
## continue check (and the scene it reloads), screenshots, benchmarks, every other --pose
## and --play (manual testing) go straight into play; --pose=title shows it. A reload
## asked for by the game itself (start_mode) wins: &"create" after New Empire or a new run,
## &"title" after quitting to the title.
static func shows_title(switches: Dictionary, start_mode := &"") -> bool:
	if start_mode == &"create":
		return false
	if str(switches.get("--pose", "")) in ["title", "title_confirm", "title_unreadable", "title_no_zones"]:
		return true
	if switches.has("--continue-check") or switches.has("--autotest"):
		return false
	if start_mode == &"title":
		return true
	return not switches.has("--play") and not QuietRun.is_quiet_run(switches)

## The seed asked for with --seed=N (or another switch), or -1 for none. Only whole numbers count.
static func seed_switch(switches: Dictionary, name := "--seed") -> int:
	var s := str(switches.get(name, ""))
	return int(s) if s.is_valid_int() and int(s) >= 0 else -1

## Reads the baked turf zones before the save. Without them the zones have to be cut from
## the map, and could give the ids in a save to other ground: this run then can't be saved,
## and the saved one is left alone (SaveGame.locked). The title and a toast say why.
func _load_zones() -> void:
	SaveGame.locked = false
	if live_layout:
		return
	if _zones.load_baked(WorldData.zones_data()).is_empty():
		push_warning("No usable baked turf zones; cutting them from the map, and not saving")
		SaveGame.locked = _saving

## Continues the saved run if there is one, otherwise starts a new one. A save that can't
## be read also gets a new run behind the title, but SaveGame.write() refuses to save it
## until the player picks New Empire, which keeps the old file as a backup. Places come
## from the fixed world (world.gd), not the run, so a continued run finds the bodega
## where it was; the run's seed only drives weather, car alarms and the fence's item.
## With `fresh` a new run starts whatever is saved, and the save isn't opened.
func _start_run(fresh := false) -> void:
	randomize()
	var data := SaveGame.read() if _saving and not fresh else {}
	_has_save = not data.is_empty()
	if data.is_empty():
		GameState.reset()
		GameState.turf_rev = CrewCatalog.TURF_REV
		GameState.run_seed = _seed_switch if _seed_switch >= 0 else randi()
		print("RUN new seed=%d" % GameState.run_seed)  # so a failed check's weather, alarms and fence item can be replayed with --seed
	else:
		GameState.load_save(data)
		_notice_unseen = SaveGame.has_notice(data)
		_saved_businesses = saved_businesses(data)
		_saved_item = saved_item(data)
		_saved_cars = saved_cars(data)
		print("RUN continued seed=%d cash=%d" % [GameState.run_seed, GameState.cash])
	if _saving:
		_autosave = Timer.new()
		_autosave.wait_time = AUTOSAVE_SECS
		_autosave.autostart = not GameState.on_title  # no autosave on the title
		_autosave.timeout.connect(save_run)
		add_child(_autosave)
	# Each milestone is saved as it is reached (the banner shows once, ever).
	GameState.milestone_reached.connect(_on_milestone)

func _on_milestone(_id: String) -> void:
	save_run.call_deferred()

const NOTICE_SECS := 9.0  # long enough to read two or three sentences while finding your feet

## A notice raised before the HUD existed (the old-save one, a dropped job), shown once
## the HUD is up and play has started. The conversion notice counts as seen when it has
## been up for its whole time in play (a pause stops the clock).
func _show_queued_toast() -> void:
	if GameState.queued_toast != "":
		hud.show_toast(GameState.queued_toast, NOTICE_SECS)
		GameState.queued_toast = ""
	if _has_save and not GameState.look_offered:  # a run from before the character creator
		hud.show_toast(Strings.t("shop_hint"), NOTICE_SECS)
	if _notice_unseen:
		get_tree().create_timer(NOTICE_SECS, false).timeout.connect(_on_notice_seen)

func _on_notice_seen() -> void:
	_notice_unseen = false

## Marks a save as the conversion does while the notice hasn't been seen, so leaving
## before then shows it again next time.
func _mark_notice(data: Dictionary) -> void:
	if _notice_unseen:
		data["notice"] = "grown"

## Writes the run to disk. False if it couldn't. Does nothing until the gameplay objects
## exist, or on the title, where the run isn't being played: that is true, as nothing is
## lost by leaving then.
func save_run() -> bool:
	if not _saving or not _placed.has("bodega") or GameState.on_title:
		return true
	if SaveGame.locked:
		return false  # the player was told when the run started
	var at: Vector3 = _player.save_spot()  # a killed player in the fall saves where they'll wake
	if _player.in_vehicle():
		# A run saved at the wheel comes back on foot beside where the car was (the car
		# itself isn't saved): the exit spot, moved onto the nearest pavement.
		var out: Vector3 = _player.vehicle.exit_spot()
		if out == DrivableCar.NO_SPOT:
			out = at
		var foot := foot_spot_near(Vector2(out.x, out.z))
		at = Vector3(foot.x, 0.3, foot.y)
	GameState.pos = [at.x, at.y, at.z]
	GameState.hp = _player.save_health()
	GameState.push = pushes.to_save()
	var data := GameState.to_save()
	var businesses := {}
	for key in BusinessCatalog.ids():
		if _placed.has(key):
			businesses[key] = {"owned": _placed[key].owned, "register": _placed[key].register}
	data["businesses"] = businesses
	data["carrying"] = _player.carrying
	var cars := {}
	var placed_cars: Array = _placed.get("cars", [])
	for i in placed_cars.size():
		if placed_cars[i].time_left() > 0.0:
			cars[str(i)] = placed_cars[i].time_left()
	data["cars"] = cars
	_mark_notice(data)
	var ok: bool = SaveGame.write(data)
	_note_save(ok)
	return ok

## Tells the player when the run can't be saved: once, not at every autosave, until a
## save has worked again.
func _note_save(ok: bool) -> void:
	if not ok and not _save_failed:
		push_warning("Could not save the run to %s" % SaveGame.path)
		GameState.toast.emit(Strings.t("save_failed"))
	_save_failed = not ok

## The broken-into cars in a save: car index -> seconds left until it is back. Bad
## entries are dropped; a save from before #83 has none, so every car is ready.
static func saved_cars(d: Dictionary) -> Dictionary:
	var out := {}
	var src = d.get("cars")
	if typeof(src) != TYPE_DICTIONARY:
		return out
	for k in src:
		var v = src[k]
		if not (str(k).is_valid_int() and (v is float or v is int)):
			continue
		var secs := clampf(float(v), 0.0, CarTarget.RESPAWN)
		if secs > 0.0 and int(str(k)) >= 0:
			out[int(str(k))] = secs
	return out

## Each business's saved state ({"owned", "register"}) by key. Saves from before
## the laundromat kept only the bodega, under "bodega"; they still load.
static func saved_businesses(d: Dictionary) -> Dictionary:
	var src = d.get("businesses")
	if typeof(src) != TYPE_DICTIONARY:
		src = {"bodega": d.get("bodega")}
	var out := {}
	for key in BusinessCatalog.ids():
		if typeof(src.get(key)) == TYPE_DICTIONARY:
			out[key] = src[key]
	return out

## Whether a business's saved state says it is owned.
static func saved_owned(st: Dictionary) -> bool:
	return st.get("owned") is bool and st.owned

## The goods the player carried in a save, or "" if none or not something the fence buys.
static func saved_item(d: Dictionary) -> String:
	return Fence.known(d.get("carrying"))

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		save_run()
		Leave.quit(get_tree())
	elif what == NOTIFICATION_ENTER_TREE:
		get_tree().auto_accept_quit = false  # closing the window saves and hushes first
	elif what == NOTIFICATION_EXIT_TREE:
		get_tree().auto_accept_quit = true

func _load_local() -> String:
	return local_map([BUNDLED_PATH, cache_path()])

## The first of these map files that is there and usable, or "" to download one.
static func local_map(paths: Array) -> String:
	for path in paths:
		if not FileAccess.file_exists(path):
			continue
		var text := FileAccess.get_file_as_string(path)
		var why := MapData.problem(text)
		if why == "":
			return text
		push_warning("Ignoring map data in %s: %s" % [path, why])
		if path == cache_path():
			DirAccess.remove_absolute(path)  # a bad cache must not block a fresh download
	return ""

## Where the download is kept. The name goes by what is asked for, so a cache of another
## area (the first, smaller map was les_cache.json) is never taken for this one.
static func cache_path() -> String:
	return CACHE_PATH % _map_query().md5_text().left(8)

## What the download asks for: the box round the outline. city_builder.gd leaves out what
## lies outside it.
static func _map_query() -> String:
	var area := Outline.bounds()
	var nw := CityBuilder.new().to_lat_lon(area.position)
	var se := CityBuilder.new().to_lat_lon(area.end)
	return MapData.query(se.x, nw.y, nw.x, se.y)

func _download() -> void:
	var q := _map_query()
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
	# The wait for the download doesn't count.
	var waited := Time.get_ticks_msec() - _startup[2]
	for i in 3:
		_startup[i] += waited
	var text := body.get_string_from_utf8()
	var why := MapData.problem(text)
	if why != "":
		_download_failed(why)
		return
	# Cache only data that passed the check, so one bad download can't stick.
	MapData.save_atomic(cache_path(), text)
	build_city(text)

func _download_failed(why: String) -> void:
	_loading_label.text = "Map download failed (%s). Check your connection and press R to try again." % why
	if title != null:
		title.set_status(_loading_label.text)
	elif creator != null:
		creator.note = _loading_label.text
		creator.board.queue_redraw()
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
	var t0 := Time.get_ticks_msec()
	var data = JSON.parse_string(text)
	_startup[3] = Time.get_ticks_msec()
	if typeof(data) != TYPE_DICTIONARY or not data.has("elements"):
		_loading_label.text = "Map data was not valid OSM JSON."
		_map_failed("map data was not valid OSM JSON")
		return
	_builder = CityBuilder.new()
	_builder.build(data, _city)
	Waterfront.build(_builder, _city)
	_places = Placement.new(get_world_3d(), _builder.roads, _builder.street_samples)
	_places.no_foot = _builder.no_foot
	var we := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if _builder.facade_material and we:
		var day_night := DayNight.new()
		day_night.setup($Sun, we.environment, _builder.facade_material)
		add_child(day_night)
		var weather := Weather.new()
		weather.setup($Sun, we.environment, _builder.street_materials)
		weather.forced = _rain_switch
		weather.forced_heat = _heat_switch
		add_child(weather)
	_cops.places = _places
	DrivableCar.edge = Outline.POLY
	DrivableCar.rescues = 0
	Player.edge = Outline.POLY
	DrivableCar.roads = _builder.roads
	_place_player(_builder.spawn_candidates, _builder.start_anchor())

	_loading_label.visible = false
	_info = "Build an empire: buy a business, reach $%d with the stash, take a block. The next milestone shows top right.\n{controls}" % GameState.GOAL_CASH
	if not GameState.on_title:
		hud.set_info(_info)
	_spawn_gameplay.call_deferred()
	var stats: Dictionary = _builder.stats
	# ms: parsing the map and building the city, so a bigger map's load time shows in every log.
	print("CITY_BUILT buildings=%d roads=%d skipped=%d ms=%d" % [stats.buildings, stats.roads, stats.skipped,
		Time.get_ticks_msec() - t0])
	_build_turf()
	_startup[4] = Time.get_ticks_msec()

## Loads the baked turf zones (or cuts them from the map: world/zones.gd) and hands them to
## world/turf.gd, which gives the rival crew its blocks on a new run and keeps the saved
## owners on a continued one.
func _build_turf() -> void:
	var t0 := Time.get_ticks_msec()
	var zones := _zones
	if zones.zones.is_empty():
		zones.build(_builder.roads, _builder.m1_box())
		zones.extend(_builder.roads, Outline.POLY, TurfAreas.AREAS)
	turf = Turf.new()
	turf.name = "Turf"
	turf.city = _city
	add_child(turf)
	turf.setup(zones, _builder.start_anchor(), GameState.turf_rev)
	print("ZONES blocks=%d zones=%d ms=%d" % [zones.blocks.size(), zones.zones.size(), Time.get_ticks_msec() - t0])

## The baked spot for a place (an id from PlaceCatalog.ids()), or {} when it has to be
## drawn from the map: with a warning if it isn't baked, or doesn't say which way it faces.
func _baked_spot(id: String) -> Dictionary:
	if live_layout:
		return {}
	var spot := WorldData.place(id)
	if spot.is_empty() or spot["dir" if PlaceCatalog.has_dir(id) else "to_street"] == Vector2.ZERO:
		push_warning("%s has no baked spot; drawing it from the map" % id)
		return {}
	return spot

## Puts the player at the baked "start" place. Not baked, it is a street point within the
## start's max_d of the start anchor (the first blocks, city_builder.gd's START_AT), drawn
## from the start's own generator, so it is the same every run.
func _place_player(candidates: Array[Vector2], anchor: Vector2) -> void:
	var baked := _baked_spot("start")
	if not baked.is_empty():
		layout["start"] = baked
		_spawn_xz = baked.xz
		_player.global_position = Vector3(_spawn_xz.x, 2.0, _spawn_xz.y)
		return
	var spec := PlaceCatalog.by_id("start")
	_start_rng = World.rng_for("start")
	var near := candidates.filter(func(p): return p.distance_to(anchor) < spec.max_d)
	if near.is_empty():
		near = candidates
	var best: Vector2 = near[_start_rng.randi() % near.size()] if not near.is_empty() else Vector2.ZERO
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

## Stands the player at the start, looking down the street. A baked start is that spot
## already; a drawn one is first moved onto a roomy sidewalk within 40 m.
func _snap_spawn_to_sidewalk() -> void:
	if not layout.has("start"):
		_draw_start()
	if layout.has("start"):
		_player.global_position = Vector3(_spawn_xz.x, 0.3, _spawn_xz.y)
		_player.velocity = Vector3.ZERO
		var f: Vector2 = layout.start.dir
		_player.face_yaw(atan2(-f.x, -f.y))

## Finds that sidewalk, drawing from the same "start" generator _place_player used, so
## this too is the same every run. Leaves the start alone if there is none.
func _draw_start() -> void:
	var spec := PlaceCatalog.by_id("start")
	var options := []
	for s in _builder.street_samples:
		var d: float = s.p.distance_to(_spawn_xz)
		if d > 40.0:
			continue
		for side in [1.0, -1.0]:
			var r = _places.curb_spot(s, side, spec.gap)
			if r != null and _places.clearance(r[0], 1.2) >= spec.min_free:
				options.append(r)
	var best = null
	if not options.is_empty():
		best = options[_start_rng.randi() % options.size()]
	if best != null:
		_spawn_xz = best[0]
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
		layout["start"] = {"xz": _spawn_xz, "to_street": ts, "dir": (along * 0.85 + ts * 0.5).normalized()}

## True if a saved position is somewhere to stand: on the map, open ground, not on a street.
func can_stand_at(p: Vector2) -> bool:
	return Outline.within(Player.edge, p) and _places.is_open(p) and not _places.on_road(p, 0.0) and (Player.edge.is_empty() or not Waterfront.past_railing(p))

## True where a job can put one of its crew down: a place to stand that the player and
## passing traffic aren't on. can_stand_at looks past both, so it could put him on top of the
## player. Neither sees a parked car or another crew member; job_spawns.gd keeps its own apart.
func can_place_crew(p: Vector2) -> bool:
	return Outline.within(Player.edge, p) and _places.is_open(p, true) and not _places.on_road(p, 0.0) and (Player.edge.is_empty() or not Waterfront.past_railing(p))

## The nearest place to stand (can_stand_at: open, off the street) within 25 m of p,
## searched in rings; p itself if there is none.
func foot_spot_near(p: Vector2) -> Vector2:
	if can_stand_at(p):
		return p
	var r := 1.0
	while r <= 25.0:
		var n := maxi(8, int(TAU * r / 1.5))
		for i in n:
			var q := p + Vector2.RIGHT.rotated(TAU * i / n) * r
			if can_stand_at(q):
				return q
		r += 1.0
	return p

## Where a run saved at p goes on: p itself if it is still a place to stand, else the
## nearest open sidewalk (the map can change between versions), or null if there is none.
func standing_spot(p: Vector2):
	if can_stand_at(p):
		return p
	var walks := []
	for s in _builder.street_samples:
		var n: Vector2 = Vector2(-s.dir.y, s.dir.x) * (s.w * 0.5 + Pedestrian.CURB)
		walks.append(s.p + n)
		walks.append(s.p - n)
	var riverside = _builder.get("promenade")
	for line in riverside if riverside != null else []:
		walks.append_array(Array(line))
	walks.sort_custom(func(a, b): return a.distance_squared_to(p) < b.distance_squared_to(p))
	for q in walks:
		if can_stand_at(q):
			return q
	return null

## A continued run puts the player back where the save left them, or on the nearest open
## sidewalk if that is no longer somewhere to stand.
func _restore_position() -> void:
	var saved: Array = GameState.pos
	if saved.size() != 3:
		return
	var from := Vector2(saved[0], saved[2])
	var at = standing_spot(from)
	if at == null:
		return
	_player.global_position = Vector3(at.x, maxf(float(saved[1]), 0.3) if at == from else 0.3, at.y)
	_player.velocity = Vector3.ZERO

func _spawn_gameplay() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	_snap_spawn_to_sidewalk()
	if _saved_item != "":
		_player.carry(_saved_item)
	_places.origin = _spawn_xz
	_restore_position()
	var used: Array = [_spawn_xz]
	var placed := {}
	jobs = JobRunner.new()
	jobs.name = "Jobs"
	jobs.player = _player
	jobs.turf = turf
	jobs.resolve = func(place: String, job: Dictionary, from: Vector2):
		var at = _resolve_job_place(place, job, from)
		if at != null and dressing != null:
			dressing.keep_way(at)
		return at
	jobs.walk = func(a: Vector2, b: Vector2) -> float: return Courier.walk_length(a, b, Courier.streets)
	jobs.zone_of = func(at: Vector2) -> String: return turf.zone_at(at) if turf != null else ""
	_job_spawns = JobSpawns.new()
	_job_spawns.holder = _city
	_job_spawns.player = _player
	_job_spawns.turf = turf
	_job_spawns.placed = placed
	_job_spawns.can_stand = can_place_crew
	jobs.spawner = _job_spawns.make
	jobs.done.connect(func(_id): save_run())  # autosave after each job
	add_child(jobs)
	var corners := Signs.corner_signs(_places, _builder.sign_spots)
	# Every place in the catalog: at its baked spot, or else drawn in order, each from its
	# own generator (world.gd), kept clear of the baked ones and the ones before it.
	var baked := {}
	for id in PlaceCatalog.ids():
		var spot := _baked_spot(id) if id != "start" else {}
		if not spot.is_empty():
			baked[id] = spot
			used.append(spot.xz)
	var cars := []
	var spots := ["start=%s" % _xz_text(_spawn_xz)]
	for spec in PlaceCatalog.ALL:
		match spec.kind:
			"start":
				pass  # placed in _place_player and _snap_spawn_to_sidewalk
			"cars":
				for i in spec.count:
					var side := 1.0 if i % 2 == 0 else -1.0
					var id := PlaceCatalog.car_id(i)
					var k: Dictionary = baked[id] if baked.has(id) else _draw_parking(id, spec, used, side)
					if k.is_empty():
						continue
					var car := CarTarget.new()
					_place(car, k.xz)
					car.rotation.y = -atan2(k.dir.y, k.dir.x) + PI / 2  # length along the street
					cars.append(car)
					layout[id] = k
					spots.append("%s=%s" % [id, _xz_text(k.xz)])
			"parking":
				# One curbside spot for a job's car: just the spot and the street's way.
				var k: Dictionary = baked[spec.id] if baked.has(spec.id) else _draw_parking(spec.id, spec, used, 1.0)
				if k.is_empty():
					continue
				var spot := Node3D.new()
				spot.name = spec.id
				_place(spot, k.xz)
				spot.rotation.y = -atan2(k.dir.y, k.dir.x) + PI / 2
				placed[spec.id] = spot
				layout[spec.id] = k
				spots.append("%s=%s" % [spec.id, _xz_text(k.xz)])
			_:
				var at: Dictionary = baked[spec.id] if baked.has(spec.id) else _draw_door(spec.id, spec, used)
				if at.is_empty():
					continue
				var node := _make_place(spec)
				if node == null:
					continue
				_place(node, at.xz, at.to_street)
				placed[spec.id] = node
				layout[spec.id] = at
				spots.append("%s=%s" % [spec.id, _xz_text(at.xz)])
	placed["cars"] = cars
	print("PLACES " + " ".join(spots))
	var courier = placed.get("courier")
	if courier:
		print("COURIER drop-off spots=%d" % courier.drops.size())
	_log_contacts(placed)
	# Alarms come from their own generator, so they move nothing placed above.
	var alarms := CarTarget.alarms_for(GameState.run_seed, cars.size())
	for i in cars.size():
		cars[i].alarm = alarms[i]
		if _saved_cars.has(i):
			cars[i].restore_looted(_saved_cars[i])
	for key in BusinessCatalog.ids():
		if placed.has(key) and _saved_businesses.has(key):
			var st: Dictionary = _saved_businesses[key]
			placed[key].restore(saved_owned(st), SaveGame.num(st, "register"))
	print("GAMEPLAY_SPAWNED bodega=%s laundromat=%s pizzeria=%s cards=%s dice=%s fence=%s cars=%d alarms=%d" % [placed.has("bodega"), placed.has("laundromat"), placed.has("pizzeria"), placed.has("cards"), placed.has("dice"), placed.has("fence"), cars.size(), alarms.count(true)])
	_placed = placed
	if not QuietRun.active:  # a normal launch
		for key in BusinessCatalog.ids():
			if placed.has(key):
				placed[key].bought.connect(func(): Moment.play(self, placed[key], hud))
	var waypoint := Waypoint.new()
	waypoint.player = _player
	waypoint.places = placed
	hud.add_child(waypoint)
	var theirs := []
	for key in ShopRules.OWN:
		if placed.has(key):
			theirs.append([Vector2(placed[key].position.x, placed[key].position.z), ShopRules.OWN[key]])
	var bare := []
	var left := []  # beside the game's own places
	_shop_fronts = Signs.shop_fronts(_builder.roads, _builder.shop_edges, _interactable_spots(), _builder.in_building, theirs, bare, left)
	# Tag spots go on shut storefronts the signs left bare, so they come after the signs.
	placed["tags"] = _place_tags(corners)
	_houses = Houses.lay(bare, _builder.street_samples, tag_gates.map(func(g): return g.stand - g.n * Graffiti.STAND))
	if _builder.facade_material:
		var own := []
		var sells := Business.SELLS.merged({"fence": Fence.SELLS})
		for key in sells:
			if placed.has(key):
				var z: Vector3 = placed[key].global_basis.z
				own.append([Vector2(placed[key].position.x, placed[key].position.z), sells[key], Vector2(z.x, z.z)])
		Signs.stock(_builder.facade_material, _shop_fronts, _builder.shop_edges, own, _houses + bare + left)
		_own_fronts = Signs.own_fronts(_builder.shop_edges, own)
	placed["shops"] = _open_shops()
	if _debug_tools:
		_debug_tools.probe_sign(_shop_fronts)
	turf.start(_player, _places, _builder.street_samples)
	pushes = Pushes.new()
	pushes.name = "Pushes"
	pushes.city = _city
	add_child(pushes)
	pushes.start(turf, _player, _builder.sign_spots)
	placed["pushes"] = pushes
	var upkeep := Upkeep.new()  # the businesses' daily bills
	upkeep.name = "Upkeep"
	add_child(upkeep)
	placed["jobs"] = jobs
	# The map: the full screen on the map action, and the minimap in the HUD's corner.
	var minimap := Minimap.new()
	hud.add_child(minimap)
	minimap.setup(_builder.roads, turf, placed, _player, waypoint)
	var map_screen := MapScreen.new()
	add_child(map_screen)
	map_screen.setup(_builder.roads, turf, placed, _player, waypoint)
	_log_job_spots()
	_spawn_traffic(8)
	PatrolCar.warm_up(_city)
	_spawn_pedestrians(PEDESTRIANS)
	knocks = Knocks.new()
	_city.add_child(knocks)
	knocks.player = _player if title == null else title.camera
	var lamps := _spawn_street_lights(corners)
	regulars = Regulars.new()
	regulars.name = "Regulars"
	_city.add_child(regulars)
	regulars.setup(_builder, _places, _player, _cops, turf, placed)
	hydrants = Hydrants.new()
	hydrants.name = "Hydrants"
	_city.add_child(hydrants)
	hydrants.setup(_player, regulars, func(p): return Regulars.street_at(_builder.sign_spots, p))
	_dress_streets(corners, lamps)
	regulars.loosen(knocks)
	for n in _city.get_children():
		if n.has_method("knock_parts"):
			knocks.add_place(n, n.knock_parts())
	_spawn_pigeons()
	_start_ambience()
	if title != null:
		_hold_for_title()
	elif creator != null:
		_hold_still()
	_tiles = Tiles.new()
	add_child(_tiles)
	# The title looks at the start, wherever the saved run left the player.
	_tiles.start(_city, _builder.tiles, corners + _shop_fronts + _houses, lamps, _player if title == null else title.camera)
	if creator != null:
		_open_creator()
	elif title == null:
		Solid.let_out(_player)
	_log_ready()
	if _debug_tools:
		_debug_tools.after_spawn(placed, _builder.street_samples, _builder.bmax, _places)

## Where the time goes from the start of the launch until the game, or the title's menu, can be
## used and its first frame has been drawn, in ms: reading the turf zones, the save, the HUD and
## the title, reading and parsing the map, building the city and its turf, and putting
## everything in it. `total` has to stay under 3000.
func _log_ready() -> void:
	await get_tree().process_frame
	var now := Time.get_ticks_msec()
	print("STARTUP zones=%d menus=%d parse=%d build=%d spawn=%d total=%d" % [_startup[1] - _startup[0], _startup[2] - _startup[1],
		_startup[3] - _startup[2], _startup[4] - _startup[3], now - _startup[4], now - _startup[0]])
	WindowIcon.apply()

## A parked car's spot drawn from the map, as world_data.gd's place() gives a baked one;
## {} if there is no room.
func _draw_parking(id: String, spec: Dictionary, used: Array, side: float) -> Dictionary:
	var k = _places.pick_parking_for(id, spec, used, side)
	return {"xz": k[0], "to_street": Vector2.ZERO, "dir": k[1]} if k != null else {}

## The same for a place on the sidewalk.
func _draw_door(id: String, spec: Dictionary, used: Array) -> Dictionary:
	var at = _places.pick_for(id, spec, used)
	return {"xz": at[1], "to_street": at[3], "dir": Vector2.ZERO} if at != null else {}

# ---------------------------------------------------------------- title screen

## Puts the title screen up (ui/title_screen.gd), with Continue when a run was loaded.
func _open_title() -> void:
	title = TitleScreen.new()
	title.state = GameState
	add_child(title)
	title.set_save(_has_save, TitleScreen.summary_text(TitleScreen.summary_of(GameState)) if _has_save else "")
	title.set_unreadable(_saving and SaveGame.status() == &"unreadable")
	if SaveGame.locked:
		title.set_notice(Strings.t("no_zones"))
	_loading_label.visible = false  # the title says it is loading
	title.continue_chosen.connect(begin_play)
	title.new_empire_chosen.connect(_on_new_empire)
	title.settings_chosen.connect(func():
		var menu = get_tree().get_first_node_in_group("pause_menu")
		if menu:
			menu.open_settings(title.settings_closed))
	title.quit_chosen.connect(func(): Leave.quit(get_tree()))
	print("TITLE shown save=%s" % _has_save)

## Once the city and its people are in place behind the title: hold the run still (the
## player, the police, turf, pushes, jobs, the businesses and anyone who fights), hide
## the player and the floating titles, and start the camera pan. Traffic, walkers, pigeons, weather and the lights
## go on as they are.
func _hold_for_title() -> void:
	_hold_still()
	title.start_pan(self, Vector3(_spawn_xz.x, 0.0, _spawn_xz.y), layout.start.dir if layout.has("start") else Vector2(0, -1))
	title.set_ready(true)

func _hold_still() -> void:
	var still: Array[Node] = [_player, _cops, turf, pushes, jobs]
	for n in get_tree().get_nodes_in_group("fighters"):
		still.append(n)
	for n in _city.get_children():
		if n is Interactable:
			still.append(n)
			# Its floating title would hang over the aerial view like a sticker.
			if n.label != null and n.label.visible:
				n.label.visible = false
				_hidden_titles.append(n.label)
	for n in still:
		if n != null and is_instance_valid(n) and not _frozen.has(n):
			_frozen[n] = n.process_mode
			n.process_mode = Node.PROCESS_MODE_DISABLED
	_player.visible = false

## Leaves the title or the character creator for play: everything held goes again, the HUD
## and the player come back with the player's camera, and the autosave starts.
func begin_play() -> void:
	if title == null and creator == null:
		return
	GameState.on_title = false
	for n in _frozen:
		if is_instance_valid(n):
			n.process_mode = _frozen[n]
	_frozen.clear()
	for l in _hidden_titles:
		if is_instance_valid(l):
			l.visible = true
	_hidden_titles.clear()
	_player.visible = true
	_player._cam.current = true
	_tiles.watch(_player)
	dressing.player = _player
	knocks.player = _player
	dressing.arrive(Vector2(_player.global_position.x, _player.global_position.z))  # behind the cut from the menus
	if title != null:
		title.dismiss()
		title = null
	if creator != null:
		creator.close()
		creator = null
	Solid.let_out(_player)  # a save from before the people and things were solid
	hud.visible = true
	if _info != "":
		hud.set_info(_info)
	if not _has_save:
		_open_run()
	_show_queued_toast()
	if _autosave != null:
		_autosave.start()
	if QuietRun.may_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	print("TITLE play")

## The first view of a new run: down the street toward the first car, with nobody walking through
## the picture, and the first steps' lines (ui/first_steps.gd).
func _open_run() -> void:
	var car := Waypoint.nearest_car(_placed.get("cars", []), _player.global_position)
	if car != null:
		var to := car.global_position - _player.global_position
		_player.face_yaw(atan2(-to.x, -to.z))
	for p in get_tree().get_nodes_in_group("pedestrians"):
		if p.global_position.distance_to(_player.global_position) < 9.0:
			p.respawn_near(_spawn_xz)
	var steps := FirstSteps.new()
	steps.player = _player
	steps.hud = hud
	add_child(steps)

## New Empire goes on to the character creator: with a run set aside the city is built again
## from nothing first; without one, the run behind the title is a new one already.
func _on_new_empire(had_save: bool) -> void:
	if had_save:
		GameState.forget_notices()  # the set-aside run's "job dropped" isn't the new run's
		GameState.start_mode = &"create"
		get_tree().reload_current_scene()
		return
	title.dismiss()
	title = null
	_make_creator()
	_open_creator()

# ---------------------------------------------------------------- the character creator

## Puts the creator's screen up. It says it is loading until _open_creator().
func _make_creator() -> void:
	_loading_label.visible = false
	creator = Creator.new()
	creator.last_time = GameState.last_look
	creator.start_chosen.connect(_on_creator_start)
	creator.title_chosen.connect(func():
		GameState.start_mode = &"title"
		get_tree().reload_current_scene())
	add_child(creator)

## Shows the creator on its block, with the world held still.
func _open_creator() -> void:
	var shops := Creator.find_fronts(_shop_fronts)
	var at: Vector2 = shops[1].xz + shops[1].n * Creator.STAND
	_tiles.focus(at)
	creator.open(self, shops, _ground_at(at))
	_tiles.watch(creator.camera)
	dressing.player = creator.camera
	knocks.player = creator.camera
	print("CREATOR open")

## Start: only now is the old run's save moved to its backup, and the new run saved.
func _on_creator_start(look: Dictionary) -> void:
	if not GameState.begin_run(look):
		creator.fail(Strings.t("title_backup_failed"))
		return
	_player.dress(GameState.look)
	begin_play()
	save_run()

# ---------------------------------------------------------------- shops during a run

## Puts a door in front of each shop of catalog/shops.gd whose sign is up, where there is
## room to stand.
func _open_shops() -> Array:
	var out := []
	for shop in ShopCatalog.OPEN:
		for s in _shop_fronts:
			var at: Vector2 = s.xz + s.n * ShopDoor.STEP
			if s.text == shop.sign and s.xz.distance_to(shop.xz) < 1.0 and can_stand_at(at):
				var door := ShopDoor.new()
				door.kind = shop.kind
				door.front = s
				door.visit = _visit_shop
				_place(door, at, s.n)
				out.append(door)
				break
	if _builder.facade_material:
		var where := PackedVector2Array(out.map(func(d): return d.front.xz))
		where.resize(5)
		_builder.facade_material.set_shader_parameter("open_shops", where)
	print("SHOPS open=%d" % out.size())
	return out

## Goes into a shop: the creator's screen, while the run stands still. A run from before the
## creator gets the whole of it, once, at its first barber.
func _visit_shop(door: Node3D) -> void:
	if creator != null or title != null or get_tree().paused:
		return
	creator = Creator.new()
	creator.look = GameState.look.duplicate(true)
	creator.visit = "free" if door.kind == "barber" and not GameState.look_offered else "shop"
	creator.start_chosen.connect(_on_shop_done)
	creator.title_chosen.connect(_leave_shop)
	add_child(creator)
	get_tree().paused = true
	hud.visible = false
	_player.visible = false
	for d in _placed.shops:
		d.label.visible = false
	if creator.visit == "free":
		_open_creator()
	else:
		creator.open_shop(self, door.kind, door.front, _ground_at(door.front.xz + door.front.n * Creator.STAND))

func _on_shop_done(look: Dictionary) -> void:
	var before: int = GameState.cash
	if creator.visit == "free":
		GameState.take_free_look(look)
	elif not GameState.buy_look(creator.place, look):
		creator.fail(Strings.t("shop_short") % [ShopCatalog.total(creator.bill()), GameState.cash])
		return
	_player.dress(GameState.look)
	_leave_shop()
	save_run()
	if GameState.cash < before:
		GameState.toast.emit("-$%d  %s" % [before - GameState.cash, Strings.t("shop_bought")])

func _leave_shop() -> void:
	get_tree().paused = false
	creator.close()
	creator = null
	hud.visible = true
	_player.visible = true
	for d in _placed.shops:
		d.label.visible = true
	_player._cam.current = true
	_tiles.watch(_player)
	dressing.player = _player
	knocks.player = _player
	if QuietRun.may_capture_mouse():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

## How high the ground is at a place.
func _ground_at(at: Vector2) -> float:
	var from := Vector3(at.x, 6.0, at.y)
	var hit := get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 12.0, 1))
	return hit.position.y if not hit.is_empty() else 0.0

## The node for one place in places.gd (not "start" or "cars"), or null for an id
## this build has no script for.
func _make_place(spec: Dictionary) -> Node3D:
	if spec.kind == "business":
		var biz := Business.new()
		biz.configure(spec.id)
		return biz
	if spec.kind == "contact" and not ContactCatalog.at_place(spec.id).is_empty():
		var c: Node3D
		if spec.id == "courier":
			c = Courier.new()
			c.drops = Courier.drop_spots(_places, _builder.street_samples)
		else:
			c = Contact.new()
		c.configure(ContactCatalog.at_place(spec.id).id)
		c.runner = jobs
		return c
	match spec.id:
		"cards":
			return CardTable.new()
		"dice":
			return StreetDice.new()
		"fence":
			return Fence.new()
		"safe_spot":
			return SafeSpot.new()
		"garage":
			return Garage.new()
	push_error("No script for place %s" % spec.id)
	return null

## A job step's place on the ground (jobs/job_runner.gd's resolver): a placed thing's
## spot for a places.gd id; for "@drop" a sidewalk drop-off 120 to 300 m from `from`,
## the courier's kind of run; for the crew and zone tokens (catalog/jobs.gd), a spot in
## a crew's zone or the player's; null when there is none.
func _resolve_job_place(place: String, _job: Dictionary, from: Vector2):
	match place:
		"@drop":
			var courier = _placed.get("courier")
			return courier.next_drop(from) if courier != null else null
		"@crew_shop":
			return crew_shop_spot()
		"@crew_mark":
			var crew: Array = turf.crew_zone_ids() if turf != null else []
			if crew.is_empty() or pushes == null:
				return null
			return pushes.gather_point(crew[World.rng_for("crew_mark").randi() % crew.size()])
		"@my_zone":
			if turf == null or pushes == null or turf.zones == null:
				return null
			var best := ""
			for z in turf.zones.zones:
				if turf.owner_of(z.id) == "player" and (best == "" or z.center.distance_to(from) < turf.zones.by_id(best).center.distance_to(from)):
					best = z.id
			return pushes.gather_point(best) if best != "" else null
	var node = _placed.get(place)
	if node is Node3D:
		return Vector2(node.global_position.x, node.global_position.z)
	return null

## The sidewalk in front of a shop in a zone a crew holds, for a job that leans on a
## shop owner: one of the shop signs in crew turf, picked by the fixed world's
## "crew_shop" generator (the same shop each time while the crew holds the same zones),
## then the nearest spot to stand. null if no crew zone has a shop sign.
func crew_shop_spot():
	if turf == null:
		return null
	var fronts := []
	for f in _shop_fronts:
		if turf.crew_held(turf.zone_at(f.xz)):
			fronts.append(f.xz)
	if fronts.is_empty():
		return null
	var front: Vector2 = fronts[World.rng_for("crew_shop").randi() % fronts.size()]
	var at := foot_spot_near(front)
	return at if can_stand_at(at) else null

## One JOB_SPOTS log line: where the jobs' crew-turf spots fall this run, so a job that
## can't find one shows in any run's log.
func _log_job_spots() -> void:
	var parts := []
	for place in ["@crew_shop", "@crew_mark"]:
		var at = _resolve_job_place(place, {}, Vector2.ZERO)
		parts.append("%s=%s%s" % [place.trim_prefix("@"), _xz_text(at) if at != null else "none", (" zone=" + turf.zone_at(at)) if at != null else ""])
	print("JOB_SPOTS " + " ".join(parts))

## One CONTACTS log line: where each contact stands, its zone and who holds it, so a
## contact that must stand outside the crew's turf can be checked from any run's log.
func _log_contacts(placed: Dictionary) -> void:
	var parts := []
	for c in ContactCatalog.ALL:
		var node = placed.get(c.place)
		if node == null:
			parts.append("%s=missing" % c.id)
			continue
		var xz := Vector2(node.global_position.x, node.global_position.z)
		var zone: String = turf.zone_at(xz) if turf != null else ""
		parts.append("%s=%s zone=%s owner=%s rep=%d" % [c.id, _xz_text(xz), zone, turf.owner_of(zone) if turf != null else "", c.rep])
	print("CONTACTS " + " ".join(parts))

## A ground position rounded to whole metres, for the PLACES log line.
static func _xz_text(p: Vector2) -> String:
	return "(%d,%d)" % [roundi(p.x), roundi(p.y)]

## The crew's tag spots, at the baked gates (world_data.gd), so saved tags find them.
func _place_tags(corners: Array) -> Array:
	if not live_layout:
		tag_gates = WorldData.tag_gates()
		if tag_gates.is_empty():
			push_warning("No baked tag gates; drawing them from the map")
	var from := "from the baked gates"
	if tag_gates.is_empty():
		from = "of %d bare fronts" % _draw_gates(corners)
	var spots := []
	for c in tag_gates:
		var spot := Graffiti.new()
		spot.pay = Graffiti.pay_for(c.w)
		spot.style = Graffiti.style_for(c.stand)
		_place(spot, c.stand, c.n)
		spot.apply_saved()
		spots.append(spot)
	print("TAG_SPOTS %d %s, %d tagged" % [spots.size(), from, spots.filter(func(s): return s.tagged).size()])
	return spots

## Picks the tag gates from the map: shut storefronts on the main streets, clear of shop
## signs, street signs and gameplay, drawn from the fixed world's "tags" generator
## (world.gd), so they are the same every run. Returns how many fronts there were to pick from.
func _draw_gates(corners: Array) -> int:
	var avoid := []
	for d in _shop_fronts + corners:
		avoid.append(Vector3(d.xz.x, d.xz.y, Graffiti.SIGN_CLEAR))
	for p in _interactable_spots():
		avoid.append(Vector3(p.x, p.y, Graffiti.GAMEPLAY_CLEAR))
	var cands := Graffiti.candidate_fronts(_builder.shop_edges, _places.on_road, _places.is_open, _builder.street_samples, avoid)
	tag_gates = Graffiti.choose(cands, _spawn_xz, Graffiti.SPOTS, World.rng_for("tags"))
	return cands.size()

func _spawn_traffic(count: int) -> void:
	# Cars start spread over the longest streets within reach of the player, away from each other.
	var traffic_paths: Array = _builder.traffic_paths
	var here := Vector2(_player.global_position.x, _player.global_position.z)
	var near := func(p: Vector2) -> bool: return p.distance_to(here) < TrafficCar.RESPAWN_REACH
	var paths := traffic_paths.filter(func(tp): return Array(tp.pts).any(near))
	if paths.is_empty():
		paths = traffic_paths.duplicate()
	paths.sort_custom(func(a, b): return StreetTrim.length_of(a.pts) > StreetTrim.length_of(b.pts))
	paths = paths.slice(0, 12)
	var n := 0
	for i in count:
		if paths.is_empty():
			break
		var tp: Dictionary = paths[i % paths.size()]
		var pts: PackedVector2Array = tp.pts
		var seg := randi() % (pts.size() - 1)
		for tries in 20:
			if near.call(pts[seg]):
				break
			seg = randi() % (pts.size() - 1)
		var car := TrafficCar.new()
		car.player = _player
		car.bounds = Outline.POLY
		car.network = traffic_paths
		car.places = _places
		car.open_check = _places.walkable
		_city.add_child(car)
		car.start(pts, tp.w * 0.5, seg, 1 if i % 2 == 0 else -1)  # one way, whatever is asked, on a one-way street
		n += 1
	print("TRAFFIC cars=%d paths=%d" % [n, traffic_paths.size()])

## People on the sidewalks of the drivable streets 15-90 m from the start. They use
## their own random numbers, so they move nothing the run's seed places.
func _spawn_pedestrians(count: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var streets: Array = _builder.foot_paths
	var n := 0
	for i in count:
		for tries in 10:
			var spot := Pedestrian.pick_spot(streets, _spawn_xz, rng, 15.0, 90.0)
			if spot.is_empty():
				break
			var at := Pedestrian.sidewalk_point(spot.pts[spot.seg], spot.pts[spot.seg + 1], spot.t, spot.w * 0.5, spot.side)
			if not _places.walkable(at) or Pedestrian.at_front(get_tree(), at):
				continue
			var ped := Pedestrian.new()
			ped.rng.seed = rng.randi()
			ped.who = Crowd.PEDESTRIANS[i % Crowd.PEDESTRIANS.size()]
			ped.player = _player
			ped.network = streets
			ped.open_check = _places.walkable
			_city.add_child(ped)
			ped.start(spot.pts, spot.w * 0.5, spot.seg, spot.side, 1 if rng.randf() < 0.5 else -1, spot.t)
			n += 1
			break
	print("PEDESTRIANS %d" % n)

## Where everything the player can use stands.
func _interactable_spots() -> Array:
	return _city.get_children().filter(func(n): return n is Interactable).map(func(n): return Vector2(n.global_position.x, n.global_position.z))

## Street lamps along the main streets, clear of sign posts, businesses and parked cars.
## Placed after everything else and without colliders, so they move nothing.
func _spawn_street_lights(corners: Array) -> Node3D:
	var avoid := _interactable_spots() + corners.map(func(d): return d.xz)
	var spots := StreetLights.lamp_spots(_builder.street_samples, _places.is_open, _places.on_road, avoid)
	var moved := Doors.between(spots, _builder.front_walls, func(p: Vector2) -> bool:
		var off: float = -_builder.ground.to_curb(p)
		return off > StreetLights.CURB - 0.15 and off < StreetLights.CURB + 0.3 and _places.is_open(p) and not _places.on_road(p, 0.2) \
			and avoid.all(func(q): return q.distance_squared_to(p) > StreetLights.AVOID * StreetLights.AVOID))
	spots.append_array(StreetLights.promenade_spots(_builder.promenade))
	var lamps := StreetLights.new()
	lamps.name = "StreetLights"
	lamps.player = _player
	_city.add_child(lamps)
	lamps.build(spots)
	print("STREET_LIGHTS %d, %d of them moved to between two shops" % [spots.size(), moved])
	Pedestrian.note_posts(spots.map(func(s): return [s.p, 0.1]) + corners.map(func(d): return [d.xz, 0.05]), _builder.foot_paths, _places.is_open)
	return lamps

## Parked cars, trash, awnings, signs and the rest (world/dressing.gd), and the light that lamps
## and signs throw on the street. After everything else, so that it moves nothing.
func _dress_streets(corners: Array, lamps: Node3D) -> void:
	var keep_off := []
	for n in _city.get_children():
		if n is Interactable:
			keep_off.append(Vector3(n.global_position.x, n.global_position.z, 4.0))
	for spot in [_spawn_xz] + layout.values().map(func(l): return l.xz):
		keep_off.append(Vector3(spot.x, spot.y, 4.0))
	keep_off.append_array(regulars.keep_off())
	keep_off.append_array(hydrants.keep_off())
	for d in corners:
		keep_off.append(Vector3(d.xz.x, d.xz.y, 2.0))
	for s in lamps.spots:
		keep_off.append(Vector3(s.p.x, s.p.y, 0.3))
	var doors := _doors(corners, lamps)
	dressing = Dressing.new()
	for h in _houses:
		keep_off.append(Vector3(h.xz.x + h.n.x + h.n.y * h.house.x, h.xz.y + h.n.y - h.n.x * h.house.x, 1.0))
	# No fire escape over the signs of the places the player can buy, nor over the fence's.
	for key in ShopRules.OWN:
		if _placed.has(key):
			var p := Vector2(_placed[key].global_position.x, _placed[key].global_position.z)
			_builder.escapes = _builder.escapes.filter(func(e): return e.p.distance_to(p) > e.w * 0.5 + 1.4)
	dressing.setup(_builder, _shop_fronts + _houses, keep_off, _ways_in(), doors, lamps.spots.map(func(s): return s.p))
	dressing.player = _player if title == null else title.camera
	_city.add_child(dressing)
	var area := Outline.bounds().grow(60.0)
	var glow := StreetGlow.new(area)
	for h in lamps.heads:
		glow.add(Vector2(h.x, h.z), StreetLights.POOL, StreetLights.WARM, StreetLights.POOL_LIGHT)
	lamps.pools = glow
	Dressing.light(glow, _shop_fronts + _houses)
	if layout.has("cards"):  # no street lamp reaches into that alley: one on the wall by the table
		var at: Vector2 = layout.cards.xz
		var best := {}
		for w in _builder.upper_walls:
			var on := Geometry2D.get_closest_point_to_segment(at, w.a + w.along * 0.6, w.a + w.along * (w.l - 0.6))
			if w.n.dot(at - on) > 0.3 and at.distance_to(on) < 9.0 and (best.is_empty() or at.distance_to(on) < at.distance_to(best.on)):
				best = {"on": on, "n": w.n}
		if not best.is_empty():
			var lamp := preload("res://scripts/world/stoop.gd").lamp_alone()
			lamp.position = Vector3(best.on.x, 0, best.on.y)
			lamp.rotation.y = atan2(best.n.x, best.n.y)
			_city.add_child(lamp)
		glow.add(at, 7.5, StreetLights.WARM, 0.6)
	for n: Node3D in get_tree().get_nodes_in_group("door_lamps"):  # over the steps and the player's shops
		var p := n.to_global(Vector3(0, 0, 1.4))
		glow.add(Vector2(p.x, p.z), 5.0, StreetLights.WARM, 0.25)
	var shown: Array = Dressing.materials()
	for m in _builder.street_materials + ([_builder.facade_material] if _builder.facade_material else []):
		shown.append(m)
	glow.give(shown)
	var rain := get_tree().get_first_node_in_group("weather")
	if rain:
		rain.street_materials.append_array(Dressing.materials())

## A door in every storefront that isn't shut, clear of the lamps, the street signs, the stoops and
## whoever sits or works on the sidewalk, as far as there is room.
func _doors(corners: Array, lamps: Node3D) -> Array:
	var t0 := Time.get_ticks_msec()
	var blocks := []
	for s in lamps.spots:
		blocks.append([s.p, 0.3, 1.0])
	for d in corners:
		blocks.append([d.xz, 0.25, 1.0])
	for s in hydrants.spots:
		blocks.append([s.p, 0.4, 1.0])
	for g in regulars.groups:
		blocks.append([Vector2(g.origin.x, g.origin.z), 1.5, Doors.NEVER if g.def.seat == "stoop" else 5.0])
	for n in _city.get_children():
		if n is Interactable and not n in _placed.shops:
			blocks.append([Vector2(n.global_position.x, n.global_position.z), 1.5 if n == _placed.get("dice") else 0.9, Doors.NEVER if n == _placed.get("dice") else 3.0])
	var doors := Doors.lay(_builder.front_walls, _builder, _shop_fronts, _own_fronts, _placed.shops.map(func(s): return s.front.xz), blocks)
	if _builder.facade_material:
		Doors.chart(_builder.facade_material, doors)
	for d in doors:  # what hangs in a window keeps clear of the door
		if d.has("shop") and not d.none:
			d.shop.door = [(d.p - d.shop.xz).dot(Vector2(d.n.y, -d.n.x)), d.half]
	for d in doors:
		if d.has("shop") and d.has("gate") and not d.shop.has("door"):
			d.shop.shut = true
	for f in _shop_fronts:
		ShopRules.hang(f)
	doors = doors.filter(func(d): return not d.none)
	print("DOORS %d in %d ms" % [doors.size(), Time.get_ticks_msec() - t0])
	return doors

## What the player walks up to from the street: doors, tables, contacts, tag gates and the places
## of the jobs. A car is parked in front of none of them.
func _ways_in() -> Array:
	var out := _interactable_spots()
	for id in layout:
		if layout[id].get("to_street", Vector2.ZERO) != Vector2.ZERO:
			out.append(layout[id].xz)
	for place in ["@crew_shop", "@crew_mark"]:
		var at = _resolve_job_place(place, {}, Vector2.ZERO)
		if at != null:
			out.append(at)
	return out

## Flocks of pigeons on the sidewalks and corners near the player. Their own random
## numbers and no colliders, so they move nothing else.
func _spawn_pigeons() -> void:
	var birds := Pigeons.new()
	birds.player = _player
	birds.spots = Pigeons.spots_from(_builder.street_samples, _builder.sign_spots) + Pigeons.spots_along(_builder.promenade)
	birds.open_fn = func(p: Vector2) -> bool: return _places.is_open(p) and not _places.on_road(p, 0.5)
	birds.rng.randomize()
	_city.add_child(birds)
	birds.start()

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
