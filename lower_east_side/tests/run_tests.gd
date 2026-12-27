extends SceneTree
## Headless unit tests for the game rules. Run from the repo root:
##   godot --headless --path lower_east_side --script res://tests/run_tests.gd
## Exits 1 if any check fails.
##
## _test_cop_spot() comes from commit 12f7f20 by GitHub user flaviomartil, under the
## Apache License 2.0 (LICENSE-APACHE-2.0.txt). Changed since by TMHSDigital.

const GameStateScript := preload("res://scripts/game_state.gd")
const MapData := preload("res://scripts/map_data.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const Settings := preload("res://scripts/settings.gd")
const SaveGame := preload("res://scripts/save_game.gd")
const QuietRun := preload("res://scripts/quiet_run.gd")

const GROUPS := ["cash", "goal", "bust", "heat", "map_data", "card_timing", "road_grid", "glitches", "gamepad", "cop_spot", "settings", "pause", "save", "waypoint", "results", "card_assist", "controls", "ui_scale", "hud_fit", "info", "city_builder", "traffic", "map_failed", "register_full", "run_counts", "keys", "dice", "business", "card_table", "car_fence", "cop_count", "pizzeria", "car_alarm", "lay_low", "fence_wanted", "pedestrians", "day_night", "courier", "movement_feel", "witnesses", "street_lights"]

var _failed := 0
var _passed := 0
var _finished: Array[String] = []
var _les := {}
var _times := {}  # test file, or this one's own groups -> ms it took

func _initialize() -> void:
	QuietRun.engage({}, true)  # silent and out of the way, even if run without --headless
	load("res://scripts/vehicles/tires.gd").luck = 1.0  # no tire bursts by chance
	# Runs once the autoloads exist (hud.gd refers to the GameState autoload).
	var t0 := Time.get_ticks_msec()
	_test_cash()
	_test_goal()
	_test_bust()
	_test_heat()
	_test_map_data()
	_test_card_timing()
	_test_road_grid()
	await _test_glitches()
	_test_gamepad()
	_test_cop_spot()
	_test_settings()
	await _test_pause()
	await _test_save()
	_test_waypoint()
	_test_results()
	_test_card_assist()
	_test_controls()
	_test_ui_scale()
	_test_hud_fit()
	await _test_info()
	_test_city_builder()
	await _test_traffic()
	_test_map_failed()
	await _test_register_full()
	await _test_run_counts()
	_test_keys()
	await _test_dice()
	await _test_business()
	await _test_card_table()
	await _test_car_fence()
	_test_cop_count()
	_test_pizzeria()
	await _test_car_alarm()
	await _test_lay_low()
	await _test_fence_wanted()
	_test_pedestrians()
	_test_day_night()
	await _test_courier()
	await _test_movement_feel()
	await _test_witnesses()
	_test_street_lights()
	_times["run_tests.gd"] = Time.get_ticks_msec() - t0
	await _run_test_files()
	if not _les.is_empty():
		_les.city.free()
		_les.clear()
	# A script error aborts a test function without failing a check; catch that here.
	for g in GROUPS:
		_check(g in _finished, "test group '%s' ran to the end" % g)
	_print_times(Time.get_ticks_msec() - t0)
	print("TESTS %d passed, %d failed" % [_passed, _failed])
	# Sounds the tests started (a break-in, a sale) would still hold their streams at
	# exit, which the engine reports as leaks: stop them and let the audio thread let go.
	for p in root.find_children("*", "AudioStreamPlayer", true, false):
		p.stop()
		p.queue_free()
	await create_timer(0.1).timeout
	quit(1 if _failed > 0 else 0)

## Where the run's time went: the total, then each file from the slowest.
func _print_times(total: int) -> void:
	print("TIMES total %.1f s" % (total / 1000.0))
	var files := _times.keys()
	files.sort_custom(func(a, b): return _times[a] > _times[b])
	for f in files:
		print("TIMES %6.1f s  %s" % [_times[f] / 1000.0, f])

## More test groups live in their own files, res://tests/test_*.gd, so new work
## doesn't have to edit this one. Each file has `const GROUP := "name"` and
## `static func run(t: SceneTree) -> void` (it may await): it checks with
## t._check(ok, what) and ends with t._finished.append(GROUP).
## A file that doesn't parse, has no run(), stops on a script error or never
## finishes fails the run with its name, and the files after it still run.
func _run_test_files() -> void:
	var files := Array(DirAccess.get_files_at("res://tests"))
	files.sort()
	for f: String in files:
		f = f.trim_suffix(".remap")
		if not (f.begins_with("test_") and f.ends_with(".gd")):
			continue
		var s = load("res://tests/" + f)
		var ok: bool = s is GDScript and s.can_instantiate() \
			and s.get_script_method_list().any(func(m): return m.name == "run")
		_check(ok, "tests/%s loads and has a run(t) function" % f)
		if not ok:
			continue
		var group: String = s.get("GROUP") if s.get("GROUP") != null else f
		var t0 := Time.get_ticks_msec()
		var ended := await _run_file(s)
		_times[f] = Time.get_ticks_msec() - t0
		_check(ended, "tests/%s finished within %d s" % [f, FILE_TIMEOUT])
		_check(group in _finished, "test group '%s' (%s) ran to the end" % [group, f])

## How long one test file may take. A coroutine stopped by a script error after an
## await never returns, so without this the whole run would hang there.
const FILE_TIMEOUT := 120

## The physics runs this many times faster than the clock for a file that asks: see fast().
const FAST := 16

## Lets the physics run as fast as it can, up to FAST times the clock, in the same steps of
## 1/60 s: for a file whose checks wait for physics steps, not for the clock. A frame's delta
## and create_timer() count that faster time too. Off again when the file ends.
func fast(on := true) -> void:
	Engine.time_scale = FAST if on else 1.0
	Engine.physics_ticks_per_second = 60 * int(Engine.time_scale)

## The bundled map built as the game builds it, once for every file that asks: {data (the
## parsed map), builder (city_builder.gd), city (its Node3D), ms (how long that took)}. A file
## puts the city in the tree if it needs to, takes it out again, and leaves all of it as it was.
func les() -> Dictionary:
	if _les.is_empty():
		var t0 := Time.get_ticks_msec()
		_les.data = JSON.parse_string(FileAccess.get_file_as_string("res://data/les.json"))
		_les.builder = load("res://scripts/city_builder.gd").new()
		_les.city = Node3D.new()
		_les.builder.build(_les.data, _les.city)
		_les.ms = Time.get_ticks_msec() - t0
		load("res://scripts/world/waterfront.gd").build(_les.builder, _les.city)
	return _les

## Runs one test file's run(t) and returns whether it returned in time.
func _run_file(s: GDScript) -> bool:
	var state := {"done": false}
	# Every file starts inside a physics step: there move_and_slide() goes 1/60 s at a time, and
	# not by however long the last frame took (a cop on foot walked out of reach of an arrest
	# on a busy PC).
	await physics_frame
	var go := func():
		await s.run(self)
		state.done = true
	go.call()
	var waited := 0.0
	while not state.done and waited < FILE_TIMEOUT:
		await create_timer(0.1, true, false, true).timeout  # by the clock, also when fast() is on
		waited += 0.1
	fast(false)
	return state.done

func _check(ok: bool, what: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + what)

func _state() -> Node:
	return GameStateScript.new()

func _test_cash() -> void:
	var gs := _state()
	gs.add_cash(100)
	gs.add_cash(-250)
	_check(gs.cash == 0, "add_cash clamps at 0")
	gs.add_cash(50)
	_check(gs.spend(30) and gs.cash == 20, "spend takes money when there is enough")
	_check(not gs.spend(30) and gs.cash == 20, "spend refuses when there is not enough")
	gs.free()
	_finished.append("cash")

func _test_goal() -> void:
	var gs := _state()
	var fired := [0]
	gs.milestone_reached.connect(func(id):
		if id == "established":
			fired[0] += 1)
	gs.add_cash(gs.GOAL_CASH)
	_check(fired[0] == 0, "established needs a business as well as cash")
	gs.owned["bodega"] = true
	gs.add_cash(1)
	gs.add_cash(1)
	_check(fired[0] == 1 and gs.reached("established"), "established fires once when cash and a business are both there")
	gs.free()
	_finished.append("goal")

func _test_bust() -> void:
	var gs := _state()
	gs.cash = 1001
	gs.heat = 80.0
	gs.bust()
	_check(gs.cash == 501 and gs.heat == 0.0, "bust takes half the cash (rounded down) and clears heat")
	gs.bust()
	_check(gs.cash == 501, "a second bust in the grace period does nothing (#1)")
	gs._process(gs.BUST_GRACE + 0.1)
	gs.bust()
	_check(gs.cash == 251, "a bust after the grace period counts")
	gs.free()
	_finished.append("bust")

func _test_heat() -> void:
	var gs := _state()
	var levels := {24.9: 0, 25.0: 1, 49.9: 1, 50.0: 2, 74.9: 2, 75.0: 3, 99.9: 3, 100.0: 4, 150.0: 4}
	for h in levels:
		gs.heat = h
		_check(gs.heat_level() == levels[h], "heat %.1f is level %d" % [h, levels[h]])
	gs.heat = 0.0
	gs.add_heat(30.0)
	gs._process(gs.HEAT_DECAY_DELAY - 1.0)
	_check(gs.heat == 30.0, "heat holds during the decay delay")
	gs._process(2.0)
	_check(gs.heat < 30.0, "heat decays after the delay")
	gs._process(1000.0)
	_check(gs.heat == 0.0, "heat never goes below 0")
	gs.add_heat(500.0)
	_check(gs.heat == gs.HUNTED_CEILING and gs.heat_level() == 3, "ordinary crimes stop just under a Manhunt (%.1f)" % gs.heat)
	gs.add_heat(500.0, true, true)
	_check(gs.heat == 150.0, "heat is capped at 150")
	gs.free()
	_finished.append("heat")

func _test_map_data() -> void:
	var bundled := FileAccess.get_file_as_string("res://data/les.json")
	_check(MapData.problem(bundled) == "", "the bundled map is valid")
	_check(MapData.problem("") != "", "an empty download is rejected")
	_check(MapData.problem("<html>wifi login</html>") != "", "an HTML page is rejected (#2)")
	_check(MapData.problem('{"elements": []}') != "", "a download with no features is rejected")
	_check(MapData.problem('{"elements": [{"type": "way"}], "remark": "runtime error: Query timed out"}') != "",
		"an Overpass timeout remark is rejected (#2)")
	var path := "user://_test_cache.json"
	_check(MapData.save_atomic(path, "one") and MapData.save_atomic(path, "two"), "atomic save overwrites")
	_check(FileAccess.get_file_as_string(path) == "two" and not FileAccess.file_exists(path + ".tmp"),
		"atomic save leaves only the final file")
	DirAccess.remove_absolute(path)
	_map_cache()
	_finished.append("map_data")

func _map_cache() -> void:
	# The bundled map is missing and the player has a cache: only one of today's area counts.
	var Main = load("res://scripts/main.gd")
	var old := "user://les_cache.json"  # what the first, small map was cached as
	var small := '{"elements": [{"type": "way", "id": 1, "tags": {"building": "yes"}, "geometry": [{"lat": 40.72, "lon": -73.99}, {"lat": 40.721, "lon": -73.99}]}]}'
	var today: String = Main.cache_path()
	var paths := ["res://data/no_such_map.json", today]
	_check(not FileAccess.file_exists(today) and Main.local_map(paths) == "", "with no map file at all the map is downloaded")
	MapData.save_atomic(old, small)
	_check(Main.local_map(paths) == "", "nor does the first map's old cache stand in for it: downloaded too")
	_check(FileAccess.file_exists(old) and FileAccess.get_file_as_string(old) == small, "and the old cache file is left alone")
	var whole := small.replace('"id": 1', '"id": 2')
	MapData.save_atomic(today, whole)
	_check(Main.local_map(paths) == whole, "a cache of today's area is used")
	MapData.save_atomic(today, "<html>")
	_check(Main.local_map(paths) == "" and not FileAccess.file_exists(today), "a broken one is thrown away, for a fresh download")
	DirAccess.remove_absolute(old)

func _test_card_timing() -> void:
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	hud._build_timing()  # builds the bar without needing the scene tree
	hud._zone.position.x = 200.0
	var result := []
	var cb := func(hit: bool, perfect: bool): result.assign([hit, perfect])
	var cases := [
		[0.0, false, false, "needle at the start misses"],
		[_t_for(hud, 200.0 + 40.0), true, true, "needle on the yellow band is perfect"],
		[_t_for(hud, 200.0 + 10.0), true, false, "needle in the green zone hits"],
		[_t_for(hud, 200.0 + 120.0), false, false, "needle past the zone misses"],
	]
	for c in cases:
		hud._timing_cb = cb
		hud._timing = true
		hud._speed = 1.4
		hud._t = c[0]
		hud.resolve_timing()
		_check(result == [c[1], c[2]], c[3])
	hud.free()
	_finished.append("card_timing")

func _t_for(hud, x: float) -> float:
	# First time at which the needle (speed 1.4) reaches x.
	hud._speed = 1.4
	for i in 4000:
		hud._t = i * 0.0005
		if hud.needle_x() >= x:
			return hud._t
	return 0.0

func _test_road_grid() -> void:
	# The spatial grid (#3) must give exactly the same answers as scanning every segment.
	var roads = RoadGrid.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for i in 300:
		var a := Vector2(rng.randf_range(-200, 200), rng.randf_range(-200, 200))
		var b := a + Vector2.RIGHT.rotated(rng.randf() * TAU) * rng.randf_range(0.5, 60.0)
		roads.segs.append([a, b, rng.randf_range(1.0, 8.0)])
	roads.build()
	var mismatches := 0
	for i in 3000:
		var p := Vector2(rng.randf_range(-230, 230), rng.randf_range(-230, 230))
		var m: float = [0.0, 0.4, 0.5, 0.6, 2.0, 3.0][i % 6]
		var brute := false
		for r in roads.segs:
			if Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p) < r[2] + m:
				brute = true
				break
		if roads.on_road(p, m) != brute:
			mismatches += 1
	_check(mismatches == 0, "on_road with the grid matches a full scan (%d mismatches)" % mismatches)
	var rects: Array[Rect2] = []
	for i in 300:
		rects.append(Rect2(Vector2(rng.randf_range(-230, 230), rng.randf_range(-230, 230)), Vector2(rng.randf_range(2, 40), rng.randf_range(2, 40))))
	var with_grid := rects.map(func(r): return roads.street_crosses(r))
	roads.drop_grid()  # no grid: street_crosses scans every segment
	var full_scan := rects.map(func(r): return roads.street_crosses(r))
	_check(with_grid == full_scan, "street_crosses with the grid matches a full scan")
	_finished.append("road_grid")

func _test_glitches() -> void:
	# #10: buying a business with enough cash left over completes the goal.
	var gs := _state()
	gs.cash = gs.GOAL_CASH + 600
	_check(gs.spend(600), "spend works with enough cash")
	gs.add_business("bodega")
	_check(gs.reached("established"), "buying a business with $%d left reaches established" % gs.GOAL_CASH)
	# #10: a bust is visible for a moment, so a cancelled card game skips its penalty.
	_check(not gs.just_busted(), "no bust yet")
	gs.bust()
	_check(gs.just_busted(), "just_busted() is true right after a bust")
	gs._process(gs.BUST_GRACE + 0.1)
	_check(not gs.just_busted(), "just_busted() clears after the grace period")
	gs.free()
	# #10: a looted car gets its exact colour back when it respawns.
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar carrying := \"\"\nfunc carry(item, _other: Variant = null): carrying = item\n"
	fake.reload()
	var player: Node3D = fake.new()
	var car: Node3D = load("res://scripts/car_target.gd").new()
	root.add_child(player)
	root.add_child(car)
	await process_frame  # let _ready build the marker
	var paint: Color = car.marker.mesh.material.albedo_color
	for i in 3:
		car.use(player)
		player.carrying = ""
		car._process(car.RESPAWN + 0.1)
	_check(car.marker.mesh.material.albedo_color.is_equal_approx(paint), "a car keeps its colour after three break-ins")
	car.free()
	player.free()
	root.get_node("GameState").heat = 0.0
	_finished.append("glitches")

func _test_gamepad() -> void:
	# #13: every action gets a controller binding, once.
	var player_script = load("res://scripts/player.gd")
	player_script.add_gamepad_bindings()
	player_script.add_gamepad_bindings()
	for action in ["move_left", "move_right", "move_forward", "move_back", "jump", "interact", "sprint"]:
		var pads := InputMap.action_get_events(action).filter(
			func(e): return e is InputEventJoypadButton or e is InputEventJoypadMotion)
		_check(pads.size() == 1, "%s has exactly one controller binding (got %d)" % [action, pads.size()])
	var jump_pad := InputEventJoypadButton.new()
	jump_pad.button_index = JOY_BUTTON_A
	jump_pad.pressed = true
	_check(InputMap.event_is_action(jump_pad, "jump"), "A jumps")
	var stick := InputEventJoypadMotion.new()
	stick.axis = JOY_AXIS_LEFT_Y
	stick.axis_value = -1.0
	_check(InputMap.event_is_action(stick, "move_forward"), "left stick up moves forward")
	_finished.append("gamepad")

func _test_cop_spot() -> void:
	# #16: pick from samples already in the ring, so a tick never misses them.
	var sub := GDScript.new()
	sub.source_code = "extends \"res://scripts/cop_director.gd\"\n" \
		+ "var open_points := []\n" \
		+ "var seen_points := []\n" \
		+ "func _is_open(p: Vector2) -> bool:\n\treturn p in open_points\n" \
		+ "func _can_see(p: Vector2, to: Vector3) -> bool:\n\treturn p in seen_points\n"
	sub.reload()
	var director: Node = sub.new()
	var near := Vector2(5, 0)
	var a := Vector2(20, 0)
	var b := Vector2(30, 0)
	var far := Vector2(80, 0)
	var samples := [{"p": near}, {"p": a}, {"p": b}, {"p": far}]
	director.open_points = [near, a, b, far]
	director.seen_points = [b]
	_check(director._cop_spot_in(Vector2.ZERO, Vector3.ZERO, samples) == b,
		"a visible sample in the ring is chosen")
	director.seen_points = []
	var spot = director._cop_spot_in(Vector2.ZERO, Vector3.ZERO, samples)
	_check(spot == a or spot == b, "without line of sight, any sample in the ring is chosen")
	samples = [{"p": near}, {"p": far}]
	_check(director._cop_spot_in(Vector2.ZERO, Vector3.ZERO, samples) == far,
		"with an empty ring the nearest open sample beyond 18 m is used")
	director.open_points = [near]
	samples = [{"p": near}, {"p": a}]
	_check(director._cop_spot_in(Vector2.ZERO, Vector3.ZERO, samples) == null,
		"no open sample beyond 18 m means no spawn")
	director.free()
	_finished.append("cop_spot")

func _test_settings() -> void:
	# #9: settings are kept in a file and survive a restart; a bad file means defaults.
	var real_path: String = Settings.path
	Settings.path = "user://_test_settings.cfg"
	DirAccess.remove_absolute(Settings.path)
	Settings.load_file()
	_check(Settings.get_value("mouse_sensitivity") == Settings.DEFAULTS.mouse_sensitivity, "no settings file means default sensitivity")
	Settings.set_value("mouse_sensitivity", 0.006)
	Settings.set_value("invert_y", true)
	Settings._values = {}  # forget everything, as a restart would
	_check(is_equal_approx(Settings.get_value("mouse_sensitivity"), 0.006) and Settings.get_value("invert_y") == true,
		"changed settings are read back after a restart")
	var f := FileAccess.open(Settings.path, FileAccess.WRITE)
	f.store_string("[settings]\nmouse_sensitivity=\"fast\"\ninvert_y=1\nvolume=0\n")
	f.close()
	Settings.load_file()
	_check(Settings.get_value("mouse_sensitivity") == Settings.DEFAULTS.mouse_sensitivity and Settings.get_value("invert_y") == false,
		"wrong-typed settings fall back to the defaults")
	_check(Settings.get_value("volume") == 0.0 and AudioServer.is_bus_mute(0), "volume 0 (written as an int) mutes the master bus")
	# #24: fullscreen is remembered, and only switches the window when it has to.
	_check(Settings.get_value("fullscreen") == false, "fullscreen is off by default")
	Settings.set_value("fullscreen", true)
	Settings._values = {}
	_check(Settings.get_value("fullscreen") == true, "the fullscreen choice is read back after a restart")
	_check(Settings.window_mode_for(true, DisplayServer.WINDOW_MODE_WINDOWED) == DisplayServer.WINDOW_MODE_FULLSCREEN
		and Settings.window_mode_for(false, DisplayServer.WINDOW_MODE_FULLSCREEN) == DisplayServer.WINDOW_MODE_WINDOWED,
		"turning fullscreen on or off switches the window mode")
	_check(Settings.window_mode_for(false, DisplayServer.WINDOW_MODE_MAXIMIZED) == -1
		and Settings.window_mode_for(true, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN) == -1,
		"a maximized or already fullscreen window is left alone")
	DirAccess.remove_absolute(Settings.path)
	Settings.path = real_path
	Settings.load_file()
	_finished.append("settings")

func _test_pause() -> void:
	# #9: Esc pauses everything (heat, cops) and Esc again resumes.
	var menu: CanvasLayer = load("res://scripts/pause_menu.gd").new()
	root.add_child(menu)
	await process_frame
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	menu._input(esc)
	var gs: Node = root.get_node("GameState")
	_check(paused and menu.visible, "Esc opens the pause menu and pauses the tree")
	_check(not gs.can_process(), "GameState (heat) stops while paused")
	_check(menu.can_process(), "the pause menu still runs while paused")
	menu._input(esc)
	_check(not paused and not menu.visible, "Esc again resumes")
	paused = true  # something else holds the pause (a results screen, say)
	menu._input(esc)
	_check(not menu.visible, "the pause menu does not open over another paused screen")
	paused = false
	# #25: checkboxes are visible on the dark panel, and a focused slider is outlined.
	var bg := Color(0.05, 0.05, 0.06)
	var contrast := func(a: Color, b: Color) -> float:
		var la := a.get_luminance() + 0.05
		var lb := b.get_luminance() + 0.05
		return maxf(la, lb) / minf(la, lb)
	var checks: Array = menu.find_children("*", "CheckBox", true, false)
	var box_ok: bool = not checks.is_empty()
	for c in checks:
		var off: Image = c.get_theme_icon("unchecked").get_image()
		var on: Image = c.get_theme_icon("checked").get_image()
		box_ok = box_ok and contrast.call(off.get_pixel(0, 10), bg) >= 3.0 and contrast.call(on.get_pixel(11, 11), bg) >= 3.0 \
			and off.get_pixel(11, 11).a == 0.0
	_check(box_ok, "checkbox outlines and checked fill have 3:1 contrast on the panel; unchecked is hollow")
	menu.open()  # focus needs a visible menu; open() focuses Resume a frame later
	await process_frame
	var sliders: Array = menu.find_children("*", "HSlider", true, false)
	sliders[0].grab_focus()
	await process_frame
	var framed: StyleBoxFlat = sliders[0].get_parent().get_theme_stylebox("panel")
	var focus_shown: bool = framed.border_width_top >= 2 and framed.border_color.get_luminance() > 0.8
	sliders[0].release_focus()
	await process_frame
	framed = sliders[0].get_parent().get_theme_stylebox("panel")
	_check(focus_shown and framed.border_width_top == 0, "a focused slider gets a white outline, which goes when focus leaves")
	menu.close()
	# #19: losing window focus pauses; getting it back does not resume on its own.
	menu.pause_on_focus_loss = true
	menu.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(paused and menu.visible, "losing window focus opens the pause menu")
	menu.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_check(paused and menu.visible, "getting focus back leaves the game paused")
	menu.close()
	paused = true
	menu.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not menu.visible, "focus loss does not open the menu over another paused screen")
	paused = false
	menu.free()
	_finished.append("pause")

func _test_save() -> void:
	# #8: a run survives a restart; a missing or corrupt save starts a new run.
	var real_path: String = SaveGame.path
	SaveGame.path = "user://_test_save.json"
	SaveGame.erase()
	_check(SaveGame.read().is_empty(), "no save file reads as a new run")
	var gs := _state()
	gs.cash = 1234
	gs.owned["bodega"] = true
	gs.elapsed = 321.5
	gs.run_seed = 98765
	var data: Dictionary = gs.to_save()
	data["bodega"] = {"owned": true, "register": 150}
	_check(SaveGame.write(data), "the run is written")
	gs.free()
	var back := SaveGame.read()
	var gs2 := _state()
	gs2.load_save(back)
	_check(gs2.cash == 1234 and gs2.owned.has("bodega") and gs2.run_seed == 98765 and gs2.elapsed == 321.5,
		"cash, businesses, seed and time come back after a restart")
	_check(SaveGame.num(back.bodega, "register") == 150 and back.bodega.owned == true, "the bodega's register comes back")
	# #37: heat and the goods in your hands survive a continue.
	var heated := _state()
	heated.add_heat(62.5)
	var hot: Dictionary = heated.to_save()
	heated.free()
	var cooled := _state()
	cooled.load_save(hot)
	_check(cooled.heat == 62.5 and cooled.heat_level() == 2, "heat comes back after a restart")
	cooled.load_save({"heat": 500})
	_check(cooled.heat == 150.0, "saved heat is clamped to 150")
	cooled.load_save({"heat": "hot"})
	_check(cooled.heat == 0.0, "a bad heat value loads as calm")
	cooled.free()
	var MainScript = load("res://scripts/main.gd")
	_check(MainScript.saved_item({"carrying": "camcorder"}) == "camcorder", "the carried item comes back")
	# Saves from before the 90s goods hold the old names: they come back as what the fence buys
	# now, and sell for what they always did.
	var FenceGoods = load("res://scripts/fence.gd")
	var once := {"laptop bag": 220, "GPS unit": 90, "phone": 160, "car stereo": 140, "sunglasses case": 60}
	for old: String in once:
		var now: String = MainScript.saved_item({"carrying": old})
		_check(FenceGoods.PRICES.get(now, 0) == once[old] and not now in ["laptop bag", "GPS unit", "phone"], "an old save's %s comes back as a %s, for the same $%d" % [old, now, once[old]])
	_check(MainScript.saved_item({}) == "" and MainScript.saved_item({"carrying": 7}) == "", "a save with no item loads empty-handed")
	_check(MainScript.saved_item({"carrying": "gold bar"}) == "", "an item the fence doesn't buy is dropped")
	# #36: every business's state is saved; an old save with only the bodega still loads.
	var both := {"bodega": {"owned": true, "register": 150}, "laundromat": {"owned": true, "register": 320}}
	_check(MainScript.saved_businesses({"businesses": both}) == both, "every business comes back from a save")
	_check(MainScript.saved_businesses({"bodega": {"owned": true, "register": 150}}) == {"bodega": {"owned": true, "register": 150}},
		"an older save with only the bodega still loads")
	_check(MainScript.saved_businesses({"businesses": {"laundromat": "yes", "bodega": 3}}).is_empty() and MainScript.saved_businesses({"businesses": []}).is_empty(),
		"wrong-typed business entries are ignored")
	# #20: a crash after the old save was deleted but before the new one was renamed
	# into place leaves only the temp file; it still loads, and erase() clears it.
	DirAccess.rename_absolute(SaveGame.path, SaveGame.path + ".tmp")
	_check(SaveGame.num(SaveGame.read(), "cash") == 1234, "a save left in the temp file by a crash still loads")
	SaveGame.erase()
	_check(not FileAccess.file_exists(SaveGame.path + ".tmp") and SaveGame.read().is_empty(), "erase removes the temp file too")
	var real_settings: String = Settings.path
	Settings.path = "user://_test_crash.cfg"
	Settings.set_best_time(123.0)
	_check(not FileAccess.file_exists(Settings.path + ".tmp"), "settings are written through a temp file that is renamed into place")
	DirAccess.rename_absolute(Settings.path, Settings.path + ".tmp")
	_check(Settings.best_time() == 123.0, "settings left in the temp file by a crash still load")
	DirAccess.remove_absolute(Settings.path + ".tmp")
	Settings.path = real_settings
	SaveGame.write(data)
	for junk in ["", "{not json", "[1, 2, 3]", '{"version": 999, "cash": 5}']:
		var f := FileAccess.open(SaveGame.path, FileAccess.WRITE)
		f.store_string(junk)
		f.close()
		_check(SaveGame.read().is_empty(), "a corrupt or unknown save is ignored: %s" % junk.left(20))
	gs2.load_save({"version": 1.0, "cash": "lots", "owned": "BODEGA", "seed": null, "elapsed": -5})
	_check(gs2.cash == 0 and gs2.owned.is_empty() and gs2.elapsed == 0.0 and gs2.milestones.is_empty(),
		"wrong-typed fields in a save fall back to a fresh run")
	gs2.free()
	# The bodega takes its saved state without charging for it.
	var biz: Node3D = load("res://scripts/business.gd").new()
	root.add_child(biz)
	await process_frame
	var cash_before: int = root.get_node("GameState").cash
	biz.restore(true, 9999)
	_check(biz.owned and biz.register == biz.register_cap and root.get_node("GameState").cash == cash_before,
		"a restored bodega is owned, its register is capped, and nothing is charged")
	biz.free()
	SaveGame.erase()
	SaveGame.path = real_path
	_finished.append("save")

func _test_waypoint() -> void:
	# #7: the arrow points to the fence with goods, to the bodega when it is worth a trip.
	var Waypoint = load("res://scripts/waypoint.gd")  # refers to GameState, so load after the autoloads
	var bod := func(owned: bool, register: int) -> Array: return [{"id": "bodega", "owned": owned, "price": 600, "register": register}]
	_check(Waypoint.choose("pager", 0, bod.call(false, 0)) == "fence", "carrying goods points to the fence")
	_check(Waypoint.choose("pager", 5000, bod.call(true, 400)) == "fence", "goods come first, even with a full register")
	_check(Waypoint.choose("", 100, bod.call(false, 0)) == "", "no goods and no money: no waypoint")
	_check(Waypoint.choose("", 600, bod.call(false, 0)) == "bodega", "enough cash points to the bodega for sale")
	_check(Waypoint.choose("", 5000, bod.call(true, 50)) == "", "a nearly empty register is not worth a trip")
	_check(Waypoint.choose("", 0, bod.call(true, Waypoint.COLLECT_AT)) == "bodega", "a register worth collecting points to the bodega")
	# #38: with nothing else to do, the arrow points to a car to break into.
	_check(Waypoint.choose("", 0, bod.call(false, 0), true) == "car", "a fresh run points to a car")
	_check(Waypoint.choose("", 0, bod.call(false, 0), false) == "", "no car to break into: no waypoint")
	_check(Waypoint.choose("pager", 0, bod.call(false, 0), true) == "fence", "goods still point to the fence")
	_check(Waypoint.choose("", 600, bod.call(false, 0), true) == "bodega", "a bodega you can buy still comes first")
	_check(Waypoint.choose("", 5000, bod.call(true, 0), true) == "", "with the bodega's price in hand, cars aren't worth pointing to")
	# #36: the laundromat is next once the bodega is yours.
	var with_laundry := func(bodega_owned: bool, bodega_register: int, laundry: Dictionary) -> Array:
		return [{"id": "bodega", "owned": bodega_owned, "price": 600, "register": bodega_register}, laundry.merged({"id": "laundromat"})]
	var laundry := {"owned": false, "price": 1500, "register": 0}
	_check(Waypoint.choose("", 1500, with_laundry.call(true, 0, laundry), true) == "laundromat", "with the bodega owned and the cash in hand, point to the laundromat")
	_check(Waypoint.choose("", 1500, with_laundry.call(false, 0, laundry), true) == "bodega", "the bodega is bought first")
	_check(Waypoint.choose("", 1000, with_laundry.call(true, 0, laundry), false) == "", "not enough for the laundromat: no waypoint")
	_check(Waypoint.choose("", 0, with_laundry.call(true, 0, {"owned": true, "price": 1500, "register": Waypoint.COLLECT_AT}), false) == "laundromat",
		"a laundromat register worth collecting points to it")
	_check(Waypoint.choose("", 0, with_laundry.call(true, Waypoint.COLLECT_AT, {"owned": true, "price": 1500, "register": 500}), false) == "bodega",
		"the bodega's register comes before the laundromat's")
	var FakeCar := GDScript.new()  # stands in for car_target.gd: a position and a looted flag
	FakeCar.source_code = "extends Node3D\nvar looted := false\n"
	FakeCar.reload()
	var cars := []
	for x in [30.0, 10.0, 20.0]:
		var c: Node3D = FakeCar.new()
		c.position = Vector3(x, 0, 0)
		cars.append(c)
	_check(Waypoint.nearest_car(cars, Vector3.ZERO) == cars[1], "the nearest car is chosen")
	cars[1].looted = true
	_check(Waypoint.nearest_car(cars, Vector3.ZERO) == cars[2], "looted cars are skipped")
	for c in cars:
		c.looted = true
	_check(Waypoint.nearest_car(cars, Vector3.ZERO) == null, "no car when all are looted")
	for c in cars:
		c.free()
	var cam := Transform3D.IDENTITY  # looking down -Z
	_check(is_zero_approx(Waypoint.bearing(cam, Vector3(0, 0, -10))), "a target straight ahead has bearing 0")
	_check(is_equal_approx(Waypoint.bearing(cam, Vector3(10, 0, 0)), PI / 2), "a target to the right has bearing +90 degrees")
	_check(is_equal_approx(absf(Waypoint.bearing(cam, Vector3(0, 0, 10))), PI), "a target behind has bearing 180 degrees")
	var turned := Transform3D(Basis(Vector3.UP, PI / 2), Vector3.ZERO)  # now looking down -X
	_check(is_zero_approx(Waypoint.bearing(turned, Vector3(-10, 0, 0))), "bearing follows the camera's turn")
	_finished.append("waypoint")

func _test_results() -> void:
	# #14: busts are counted and saved; the best time is kept and only beaten by a faster run.
	var gs := _state()
	gs.bust()
	gs._process(gs.BUST_GRACE + 0.1)
	gs.bust()
	_check(gs.busts == 2, "each bust is counted")
	var gs2 := _state()
	gs2.load_save(gs.to_save())
	_check(gs2.busts == 2, "the bust count is saved")
	gs2.reset()
	_check(gs2.busts == 0, "a new run starts with no busts")
	# #42: cars hit, goods sold and card hands are counted, saved and reset.
	gs.cars_hit = 7
	gs.goods_sold = 5
	gs.hands_won = 3
	gs.hands_lost = 2
	gs2.load_save(gs.to_save())
	_check([gs2.cars_hit, gs2.goods_sold, gs2.hands_won, gs2.hands_lost] == [7, 5, 3, 2], "the run counts are saved")
	gs2.load_save({"cars_hit": "many", "goods_sold": -4})
	_check(gs2.cars_hit == 0 and gs2.goods_sold == 0, "bad run counts in a save load as zero")
	gs2.load_save(gs.to_save())
	gs2.reset()
	_check([gs2.cars_hit, gs2.goods_sold, gs2.hands_won, gs2.hands_lost] == [0, 0, 0, 0], "a new run starts with no counts")
	gs.free()
	gs2.free()
	var real_path: String = Settings.path
	Settings.path = "user://_test_records.cfg"
	DirAccess.remove_absolute(Settings.path)
	var state: Node = root.get_node("GameState")
	var saved := [state.elapsed, state.busts]
	var results: CanvasLayer = load("res://scripts/results.gd").new()
	results._build()
	results.record = false
	state.elapsed = 300.0
	results.summary()
	_check(Settings.best_time() == 0.0, "the autotest and screenshot runs don't record a best time")
	results.record = true
	state.elapsed = 300.0
	_check("new best" in results.summary() and Settings.best_time() == 300.0, "the first finish sets the best time")
	state.elapsed = 400.0
	var slower: String = results.summary()
	_check(not ("new best" in slower) and "Best  5:00" in slower and Settings.best_time() == 300.0, "a slower finish keeps the old best")
	state.elapsed = 200.0
	results.summary()
	_check(Settings.best_time() == 200.0, "a faster finish sets a new best")
	var counts := [state.cars_hit, state.goods_sold, state.hands_won, state.hands_lost]
	state.cars_hit = 9
	state.goods_sold = 8
	state.hands_won = 4
	state.hands_lost = 1
	var text: String = results.summary()
	_check("Cars hit  9" in text and "Goods sold  8" in text and "Card hands  4 won, 1 lost" in text, "the results screen shows how the run was played")
	state.cars_hit = counts[0]
	state.goods_sold = counts[1]
	state.hands_won = counts[2]
	state.hands_lost = counts[3]
	Settings._values = {}
	_check(Settings.best_time() == 200.0, "the best time is kept between sessions")
	results.free()
	state.elapsed = saved[0]
	state.busts = saved[1]
	DirAccess.remove_absolute(Settings.path)
	Settings.path = real_path
	_finished.append("results")

func _test_card_assist() -> void:
	# #15: assist makes the needle at least 30% slower and the zone at least 30% wider,
	# and the perfect band is marked by shape, not only by colour.
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	hud._build_timing()
	var max_plain := 0.0
	var max_assist := 0.0
	var ok_layout := true
	for i in 200:
		hud.setup_round(false)
		max_plain = maxf(max_plain, hud._speed)
		ok_layout = ok_layout and is_equal_approx(hud._zone.size.x, hud.ZONE_WIDTH)
		hud.setup_round(true)
		max_assist = maxf(max_assist, hud._speed)
		var z: ColorRect = hud._zone
		var p: ColorRect = hud._perfect
		ok_layout = ok_layout and z.size.x >= hud.ZONE_WIDTH * 1.3 - 0.01 and z.position.x >= 0.0 \
			and z.position.x + z.size.x <= 496.0 and absf(p.position.x * 2 + p.size.x - z.size.x) < 0.01
	_check(max_assist <= 1.7 * 0.7, "with assist the needle is at least 30%% slower (fastest assisted round %.2f)" % max_assist)
	_check(max_plain > 1.1 and max_plain <= 1.7, "without assist the needle speed is unchanged")
	_check(ok_layout, "assist widens the zone by 30%+, keeps it on the bar and the perfect band centred")
	# Needle on the perfect band with assist on still pays the perfect bonus.
	hud.setup_round(true)
	var result := []
	hud._timing_cb = func(hit: bool, perfect: bool): result.assign([hit, perfect])
	hud._timing = true
	hud.force_needle_to_perfect()
	hud.resolve_timing()
	_check(result == [true, true], "a needle on the perfect band with assist on is perfect")
	# Greyscale: the band carries dark edges and white ticks that stand out from both colours.
	var lum := func(c: Color) -> float: return c.get_luminance()
	var edges: Array = hud._perfect.get_children().filter(func(n): return n is ColorRect)
	var marks_dark: bool = edges.any(func(n): return lum.call(n.color) < 0.1)
	var marks_light: bool = edges.any(func(n): return lum.call(n.color) > 0.95 and n.position.y >= 28.0)
	_check(marks_dark and marks_light and absf(lum.call(hud._zone.color) - lum.call(Color.BLACK)) > 0.2,
		"the perfect band has dark edges and white ticks below the bar")
	hud.free()
	_finished.append("card_assist")

func _test_controls() -> void:
	# #26: prompts name the button of the device in use, E on the keyboard, X on a controller.
	var Controls = load("res://scripts/controls.gd")
	var car: Node = load("res://scripts/car_target.gd").new()  # loaded at run time, like the other scene scripts
	var who := {"carrying": ""}
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_W
	Controls.note(key)
	_check(Controls.use_key() == "E" and car.prompt(who).begins_with("E:"), "keyboard play shows E prompts")
	var drift := InputEventJoypadMotion.new()
	drift.axis_value = 0.2
	_check(not Controls.note(drift) and not Controls.using_pad, "a drifting stick doesn't switch to controller prompts")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	pad.pressed = true
	_check(Controls.note(pad) and Controls.use_key() == "X" and car.prompt(who).begins_with("X:"), "pressing a controller button switches prompts to X")
	_check("Start" in Controls.hint() and not ("WASD" in Controls.hint()), "the control hint lists controller buttons")
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	hud._build_timing()
	_check(hud._timing_label.text.begins_with("Press X"), "the card game says Press X with a controller")
	Controls.note(key)
	hud._set_timing_text()
	_check(hud._timing_label.text.begins_with("Press E") and "WASD" in Controls.hint(), "back on the keyboard, it says E again")
	hud.free()
	car.free()
	_finished.append("controls")

func _test_ui_scale() -> void:
	# #27: the UI grows with big windows and never shrinks below its 1600x900 layout.
	var Main = load("res://scripts/main.gd")
	_check(Main.ui_scale(Vector2i(1600, 900)) == 1.0 and Main.ui_scale(Vector2i(1280, 720)) == 1.0, "default and small windows keep the base UI size")
	_check(is_equal_approx(Main.ui_scale(Vector2i(3840, 2160)), 2.4), "4K fullscreen scales the UI 2.4x")
	_check(is_equal_approx(Main.ui_scale(Vector2i(3440, 1440)), 1.6), "an ultrawide window scales by its height")
	_finished.append("ui_scale")

func _test_hud_fit() -> void:
	# #28: the card game hint fits its bar for both keyboard and controller wording,
	# and the heat bar sits below the cash figure.
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	var font: Font = load("res://scripts/art.gd").font()
	var widest := 0.0
	for k in ["E", "X"]:
		widest = maxf(widest, font.get_string_size(hud.TIMING_TEXT % k, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x)
	_check(widest <= 500.0, "the card game hint fits the 500 px bar (%.0f px)" % widest)
	var display: Font = load("res://scripts/art.gd").display_font()
	var cash_bottom := 16.0 + display.get_ascent(56)  # digits sit on the baseline
	root.add_child(hud)
	_check(hud.heat_bar.offset_top >= cash_bottom + 2.0, "the heat bar starts below the cash digits (bar %d, digits end %.0f)" % [hud.heat_bar.offset_top, cash_bottom])
	hud.free()
	_finished.append("hud_fit")

func _test_info() -> void:
	# #29: the pause menu lists the goal and the controls, and opens the credits page. The game
	# itself shows neither: only the first steps, a line at a time (test_opening.gd).
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	root.add_child(hud)
	hud.set_info("Goal line\n{controls}")
	var menu: CanvasLayer = load("res://scripts/pause_menu.gd").new()
	root.add_child(menu)
	await process_frame
	menu.open()
	_check(menu.about.visible and "Goal line" in menu.about.text, "the pause menu shows the goal and the controls")
	menu.show_credits()
	var page = get_first_node_in_group("credits")
	_check(page != null, "and has a credits page")
	page.close()
	menu.close()
	# #31: pausing with Start, or switching device while paused, shows that device's controls.
	var Controls = load("res://scripts/controls.gd")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_W
	Controls.note(key)
	var start := InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	start.pressed = true
	menu._input(start)
	_check(menu.visible and "Start pause" in menu.about.text and not ("WASD" in menu.about.text), "pausing with Start lists the controller controls")
	menu._input(key)
	_check("WASD" in menu.about.text, "touching the keyboard while paused switches the menu back to keyboard controls")
	menu.close()
	menu.free()
	# #35: a banner shown while another is up keeps its own time.
	hud._flash("BUSTED", 0.3)
	await create_timer(0.2).timeout
	hud._flash("GOAL", 0.3)
	await create_timer(0.2).timeout  # the first banner's time is over
	_check(hud.center_label.visible and hud.center_label.text == "GOAL", "a newer banner outlasts an older banner's timer")
	await create_timer(0.25).timeout
	_check(not hud.center_label.visible, "the newer banner hides after its own time")
	hud.free()
	_finished.append("info")

## Overpass-style way from points in local metres (x east, y south), for the city tests.
func _way(cb, kind: String, tags: Dictionary, pts: Array, id := 1) -> Dictionary:
	var geom := []
	for p in pts:
		geom.append({"lat": cb.ORIGIN.lat - p.y / cb.M_PER_LAT, "lon": cb.ORIGIN.lon + p.x / cb._m_per_lon})
	var t := tags.duplicate()
	t[kind] = tags.get(kind, "yes")
	return {"type": "way", "id": id, "tags": t, "geometry": geom}

func _test_city_builder() -> void:
	# #30: what becomes a building, a street, a traffic path or a sign, from small hand-made maps.
	var CityBuilder = load("res://scripts/city_builder.gd")
	var cb = CityBuilder.new()
	_check(is_equal_approx(cb._building_height({"height": "12 m"}, 1), 12.0), "a mapped height is used, units and all")
	_check(is_equal_approx(cb._building_height({"building:levels": "5"}, 1), 5 * 3.3 + 1.0), "otherwise the level count sets the height")
	var h1: float = cb._building_height({}, 77)
	_check(h1 >= 4 * 3.3 + 1.0 and h1 <= 6 * 3.3 + 1.0 and h1 == cb._building_height({}, 77), "unmapped buildings get 4 to 6 floors, the same each run")
	var sq := [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]
	var data := {"elements": [
		_way(cb, "building", {}, sq + [sq[0]], 11),  # closed ring
		_way(cb, "building", {}, [Vector2(0, 0), Vector2(5, 0)], 12),  # too few points
		_way(cb, "building", {"height": "10", "min_height": "30"}, sq, 13),  # base above the top
		_way(cb, "building", {"building": "roof"}, sq, 14),  # roofs over open ground are left out
		_way(cb, "highway", {"highway": "residential", "name": "Test Street"}, [Vector2(-50, 20), Vector2(50, 20)], 15),
		_way(cb, "highway", {"highway": "footway"}, [Vector2(20, -30), Vector2(20, 30)], 16),
		{"type": "way", "id": 17, "tags": {"building": "yes"}, "geometry": [{"lat": 40.72}, {"lat": 40.72, "lon": -73.99}]},
		{"type": "way", "id": 18, "tags": "junk", "geometry": "junk"},
		"not a way",
	]}
	var city := Node3D.new()
	cb.build(data, city)
	_check(cb.stats.buildings == 1, "a closed ring builds one building (got %d)" % cb.stats.buildings)
	_check(cb.stats.skipped == 4, "short outlines, a base above the top and malformed ways are skipped (got %d)" % cb.stats.skipped)
	_check(cb.bmin.is_equal_approx(Vector2(0, 0)) and cb.bmax.is_equal_approx(Vector2(10, 10)), "the map extent covers the building")
	_check(cb.stats.roads == 2 and cb.roads.segs.size() == 1, "both ways count as roads, but only the street is drivable surface")
	_check(cb.traffic_paths.size() == 1 and cb.spawn_candidates.size() == 2, "the street is a traffic path with two spawn points")
	_check(cb.street_samples.size() == 6, "a 100 m street gets a sample every 15 m (got %d)" % cb.street_samples.size())
	_check(cb.sign_spots.size() == 2 and cb.sign_spots[0].name == "Test Street", "a named street gets a sign spot at each end")
	var home: Node = cb.tiles.get(Vector2i(0, 0))
	_check(home != null and home.get_node_or_null("Buildings") != null and home.get_node_or_null("Roads") != null, "building and path meshes are added")
	_check(city.find_child("Roadway", true, false) != null and cb.ground.to_curb(Vector2(0, 20)) > 2.0 and cb.ground.to_curb(Vector2(0, 40)) < 0.0, "and the street is laid as roadway")
	city.free()
	_finished.append("city_builder")

func _test_traffic() -> void:
	# #30: at the end of a street a car turns onto one that carries on, and U-turns at a dead end.
	var TrafficCar = load("res://scripts/traffic_car.gd")
	var a := {"pts": PackedVector2Array([Vector2(0, 0), Vector2(50, 0)]), "w": 10.0}
	var on := {"pts": PackedVector2Array([Vector2(50, 0), Vector2(50, 60)]), "w": 12.0}
	var back := {"pts": PackedVector2Array([Vector2(50, 0), Vector2(10, 0)]), "w": 10.0}  # doubles back
	var car = TrafficCar.new()
	root.add_child(car)
	car.set_physics_process(false)
	car.network = [a, on, back]
	car.start(a.pts, 5.0, 0, 1)
	car._next_street()
	_check(car.path == on.pts and car._dir == 1 and car._seg == 0 and car.half_width == 6.0, "at a corner the car turns onto the street that carries on")
	car.network = [a, back]
	car.start(a.pts, 5.0, 0, 1)
	car._next_street()
	_check(car.path == a.pts and car._dir == -1, "with only a way back, the car U-turns on its own street")
	car.start(a.pts, 5.0, 0, 1)
	car._t = 0.0
	car._speed = car.CRUISE
	car.network = [a]
	car._physics_process(60.0 / car.CRUISE)  # drives 60 m: past the 50 m end
	_check(car._dir == -1 and car._t >= 0.0, "driving off a dead end turns the car around")
	# #34: past the edge of the city the car turns around once and drives back in.
	var long := {"pts": PackedVector2Array([Vector2(0, 0), Vector2(200, 0)]), "w": 10.0}
	car.network = [long]
	car.bounds = PackedVector2Array([Vector2(-10, -20), Vector2(100, -20), Vector2(100, 20), Vector2(-10, 20)])  # the city ends at x = 100
	car.start(long.pts, 5.0, 0, 1)
	car._speed = car.CRUISE
	var flips := 0
	var was: int = car._dir
	for i in 60 * 20:
		car._physics_process(1.0 / 60.0)
		if car._dir != was:
			flips += 1
			was = car._dir
	_check(flips == 1 and car.global_position.x < 90.0, "a car past the city edge turns back once (%d turns, x %.1f)" % [flips, car.global_position.x])
	car.bounds = PackedVector2Array()
	car.free()
	await process_frame
	_finished.append("traffic")

func _test_map_failed() -> void:
	# #32: a map that can't be built is logged and reported to the debug tools,
	# so a headless check run fails at once instead of waiting on the loading screen.
	var main = load("res://scripts/main.gd").new()
	main._loading_label = Label.new()
	var fake := GDScript.new()
	fake.source_code = "extends Node\nvar why := \"\"\nfunc map_failed(w): why = w\n"
	fake.reload()
	main._debug_tools = fake.new()
	main.build_city("[1, 2, 3]")
	_check("not valid" in main._loading_label.text and "not valid" in main._debug_tools.why, "invalid map data is shown and reported to the check run")
	main._debug_tools.why = ""
	main._download_failed("result 4, HTTP 0")
	_check("press R" in main._loading_label.text and "HTTP 0" in main._debug_tools.why, "a failed download is shown and reported to the check run")
	main._debug_tools.free()
	main._loading_label.free()
	main.free()
	_finished.append("map_failed")

func _test_register_full() -> void:
	# #41: a full register is announced once per fill, and again only after collecting.
	var state: Node = root.get_node("GameState")
	var biz: Node3D = load("res://scripts/business.gd").new()
	root.add_child(biz)
	await process_frame
	var said: Array[String] = []
	var listen := func(t: String):
		if "register at" in t and "is full" in t:
			said.append(t)
	state.toast.connect(listen)
	biz.restore(true, 0)
	var ticks: int = biz.register_cap / biz.income + 3
	for i in ticks:
		biz._process(biz.tick)
	_check(biz.register == biz.register_cap and said.size() == 1, "a full register is announced once (%d toasts)" % said.size())
	_check(said.size() == 1 and "Tres Lunas Grocery" in said[0] and "$%d" % biz.register_cap in said[0], "the toast names the business and the cap")
	var cash_before: int = state.cash
	biz.use(null)
	for i in ticks:
		biz._process(biz.tick)
	_check(said.size() == 2, "after collecting, the next fill is announced again")
	state.toast.disconnect(listen)
	state.cash = cash_before
	biz.free()
	_finished.append("register_full")

func _test_run_counts() -> void:
	# #42: breaking into a car and selling at the fence are counted.
	var state: Node = root.get_node("GameState")
	var saved := [state.cars_hit, state.goods_sold, state.cash, state.heat]
	var fake := GDScript.new()
	fake.source_code = "extends Node\nvar carrying := \"\"\nfunc carry(item: String, _other: Variant = null) -> void:\n\tcarrying = item\n"
	fake.reload()
	var player: Node = fake.new()
	var car: Node3D = load("res://scripts/car_target.gd").new()
	var fence: Node3D = load("res://scripts/fence.gd").new()
	root.add_child(player)
	root.add_child(car)
	root.add_child(fence)
	await process_frame
	state.cars_hit = 0
	state.goods_sold = 0
	car.use(player)
	car.use(player)  # already looted: not a second break-in
	_check(state.cars_hit == 1 and player.carrying != "", "a break-in is counted once")
	fence.use(player)
	fence.use(player)  # nothing left to sell
	_check(state.goods_sold == 1 and player.carrying == "", "a sale at the fence is counted once")
	state.cars_hit = saved[0]
	state.goods_sold = saved[1]
	state.cash = saved[2]
	state.heat = saved[3]
	for n in [player, car, fence]:
		n.free()
	_finished.append("run_counts")

func _test_keys() -> void:
	# #40: keys can be rebound, are saved, and the prompts name the new key.
	var KeyBindings = load("res://scripts/key_bindings.gd")
	var Controls = load("res://scripts/controls.gd")
	var real_path: String = Settings.path
	Settings.path = "user://_test_keys.cfg"
	DirAccess.remove_absolute(Settings.path)
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_W
	Controls.note(key)
	KeyBindings.reset()
	_check(KeyBindings.key_for("interact") == KEY_E and Controls.use_key() == "E" and "WASD move" in Controls.hint(), "the default keys match the project's")
	var car: Node = load("res://scripts/car_target.gd").new()
	_check(KeyBindings.bind("interact", KEY_F) and Controls.use_key() == "F" and car.prompt({"carrying": ""}).begins_with("F:") and "F use" in Controls.hint(),
		"a rebound use key shows in prompts and the controls line")
	car.free()
	_check(KeyBindings.bind("jump", KEY_F) and KeyBindings.key_for("jump") == KEY_F and KeyBindings.key_for("interact") == KEY_SPACE,
		"taking a key another action has swaps the two")
	_check(not KeyBindings.bind("interact", KEY_ESCAPE) and not KeyBindings.bind("jump", KEY_F11) and KeyBindings.key_for("jump") == KEY_F,
		"Esc and F11 can't be bound")
	KeyBindings.bind("move_forward", KEY_Z)
	KeyBindings.bind("move_left", KEY_Q)
	_check("ZQSD move" in Controls.hint(), "an AZERTY layout reads ZQSD in the controls line")
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	InputMap.action_add_event("jump", pad)
	KeyBindings.bind("jump", KEY_C)
	_check(InputMap.action_get_events("jump").any(func(e): return e is InputEventJoypadButton) and KeyBindings.key_for("jump") == KEY_C,
		"rebinding a key keeps the controller button")
	InputMap.action_erase_event("jump", pad)
	# A restart puts the saved keys back.
	for action in KeyBindings.ACTIONS:
		KeyBindings._set_key(action, KeyBindings.DEFAULTS[action])
	KeyBindings.apply_saved()
	_check(KeyBindings.key_for("jump") == KEY_C and KeyBindings.key_for("move_forward") == KEY_Z, "saved keys come back after a restart")
	Settings.set_section("keys", {"jump": KEY_E, "interact": KEY_E})  # two actions on one key
	KeyBindings.apply_saved()
	_check(KeyBindings.key_for("jump") == KEY_SPACE and KeyBindings.key_for("interact") == KEY_E, "a saved set with a repeated key falls back to the defaults")
	Settings.set_section("keys", {"jump": "space"})
	KeyBindings.apply_saved()
	_check(KeyBindings.key_for("jump") == KEY_SPACE, "a wrong-typed saved key falls back to the defaults")
	# The pause menu: select an action, press a key; Esc cancels.
	var menu: CanvasLayer = load("res://scripts/pause_menu.gd").new()
	menu._build()
	menu._start_rebind("interact")
	_check("press a key" in menu._key_buttons["interact"].text, "a selected action waits for a key")
	var g := InputEventKey.new()
	g.pressed = true
	g.physical_keycode = KEY_G
	_check(menu.take_key(g) and KeyBindings.key_for("interact") == KEY_G and menu._key_buttons["interact"].text == "Use: G",
		"the next key press is bound and shown")
	menu._start_rebind("interact")
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.physical_keycode = KEY_ESCAPE
	_check(menu.take_key(esc) and KeyBindings.key_for("interact") == KEY_G and menu._waiting == "", "Esc cancels a rebind")
	_check(not menu.take_key(g) and KeyBindings.key_for("interact") == KEY_G, "keys are not taken when nothing is waiting")
	menu.free()
	KeyBindings.reset()
	_check(KeyBindings.key_for("interact") == KEY_E and KeyBindings.key_for("move_forward") == KEY_W, "reset puts every key back")
	DirAccess.remove_absolute(Settings.path)
	Settings.path = real_path
	_finished.append("keys")

## Dice that land on the given faces, in order.
func _dice(faces: Array) -> Callable:
	var left := faces.duplicate()
	return func() -> int: return left.pop_front()

func _test_dice() -> void:
	# #39: street dice. 7 or 11 wins, 2, 3 or 12 loses, otherwise the point is rolled
	# until it comes back (win) or a 7 (lose).
	var DiceRules = load("res://scripts/dice_rules.gd")
	var cases := [
		[[3, 4], true, 1, 0], [[5, 6], true, 1, 0], [[1, 1], false, 1, 0], [[1, 2], false, 1, 0], [[6, 6], false, 1, 0],
		[[2, 2, 1, 2, 3, 1], true, 3, 4], [[2, 2, 3, 4], false, 2, 4], [[3, 3, 5, 6, 2, 4], true, 3, 6], [[4, 5, 6, 6, 1, 1, 6, 1], false, 4, 9]]
	var ok := true
	for c in cases:
		var g: Dictionary = DiceRules.shoot(_dice(c[0]))
		ok = ok and g.win == c[1] and g.rolls.size() == c[2] and g.point == c[3]
	_check(ok, "first-roll naturals and craps, and point games, are decided by the rules")
	var rng := RandomNumberGenerator.new()
	rng.seed = 39
	var wins := 0
	for i in 20000:
		if DiceRules.shoot(func() -> int: return rng.randi_range(1, 6)).win:
			wins += 1
	_check(absf(wins / 20000.0 - 0.493) < 0.015, "fair dice win about 49%% of games (%.3f)" % (wins / 20000.0))
	_check(DiceRules.stakes_for(0).is_empty() and DiceRules.stakes_for(30) == [25] and DiceRules.stakes_for(100) == [25, 50, 100],
		"only stakes the player can cover are offered")
	_check(DiceRules.roll_text(DiceRules.shoot(_dice([2, 2, 3, 4])), 0, 50) == "Point is 4. Roll it again before a 7."
		and DiceRules.roll_text(DiceRules.shoot(_dice([2, 2, 3, 4])), 1, 50) == "Seven out. You lose $50."
		and DiceRules.roll_text(DiceRules.shoot(_dice([6, 5])), 0, 25) == "11. You win $25.", "the panel says what each roll means")
	# The stoop game: stake, heat, cooldown, walking away and a bust.
	var state: Node = root.get_node("GameState")
	var saved := [state.cash, state.heat]
	var fake := GDScript.new()
	fake.source_code = "extends Node\nvar carrying := \"\"\nvar frozen := false\n"
	fake.reload()
	var player: Node = fake.new()
	var hud := CanvasLayer.new()
	hud.add_to_group("hud")
	var stoop: Node3D = load("res://scripts/street_dice.gd").new()
	for n in [player, hud, stoop]:
		root.add_child(n)
	await process_frame
	state.cash = 20
	state.heat = 0.0
	_check("you need $25" in stoop.prompt(player), "with less than $25 the dice game says so")
	stoop.use(player)
	_check(stoop.panel == null and not player.frozen, "with less than $25 there is no game")
	state.cash = 80
	_check(stoop.prompt(player).ends_with("Shoot dice"), "with cash the prompt offers a game")
	stoop.use(player)
	var panel = stoop.panel
	_check(panel != null and player.frozen and panel.stakes == [25, 50], "a game offers the stakes the player can cover and holds the player")
	panel.change(1)
	panel.change(1)
	_check(panel.stake() == 50, "the stake stops at the highest one offered")
	panel.roll = _dice([4, 3])
	panel.roll_dice()
	for i in 40:
		if stoop.panel == null:
			break
		panel.advance(0.1)
	_check(stoop.panel == null and not player.frozen and state.cash == 130 and state.heat == stoop.HEAT,
		"a win pays the stake, adds heat and frees the player")
	stoop.use(player)
	_check(stoop.panel == null, "the crowd needs a moment before the next game")
	stoop._process(stoop.COOLDOWN + 0.1)
	stoop.use(player)
	panel = stoop.panel
	panel.roll = _dice([1, 2])
	panel.roll_dice()
	for i in 40:
		if stoop.panel == null:
			break
		panel.advance(0.1)
	_check(state.cash == 105, "a loss takes the stake")
	stoop._process(stoop.COOLDOWN + 0.1)
	state.heat = 0.0
	stoop.use(player)
	stoop.panel.walk_away()
	_check(stoop.panel == null and not player.frozen and state.cash == 105 and state.heat == 0.0 and stoop._cooldown == 0.0,
		"walking away costs nothing")
	stoop.use(player)
	panel = stoop.panel
	panel.roll = _dice([2, 2, 3, 3, 3, 3, 1, 3])
	panel.roll_dice()
	panel.advance(0.5)
	state.bust()
	_check(stoop.panel == null and not player.frozen and state.cash == 53 and state.heat == 0.0, "a bust ends the game with no stake paid or taken")
	state._bust_grace = 0.0
	state.busts -= 1
	state.cash = 500
	state.heat = 55.0
	_check("Too hot" in stoop.prompt(player), "no dice while Wanted")
	stoop.use(player)
	_check(stoop.panel == null, "no game starts while Wanted")
	state.cash = saved[0]
	state.heat = saved[1]
	await process_frame
	for n in [player, hud, stoop]:
		n.free()
	_finished.append("dice")

func _test_business() -> void:
	# #44: buying, earning and collecting move exactly the right money.
	var state: Node = root.get_node("GameState")
	var saved := [state.cash, state.owned.duplicate(), state.milestones.duplicate()]
	var biz: Node3D = load("res://scripts/business.gd").new()
	biz.configure("bodega")
	root.add_child(biz)
	await process_frame
	state.owned = {}
	state.cash = biz.price - 1
	biz.use(null)
	_check(not biz.owned and state.cash == biz.price - 1 and state.owned.is_empty(), "a business can't be bought for less than its price")
	for i in 3:
		biz._process(biz.tick)
	_check(biz.register == 0, "a business you don't own earns nothing")
	state.cash = biz.price + 10
	biz.use(null)
	_check(biz.owned and state.cash == 10 and state.owned.has(biz.id), "buying charges the price once and records the business")
	biz._process(biz.tick * 0.5)
	_check(biz.register == 0, "no income before a full tick")
	biz._process(biz.tick * 0.5)
	_check(biz.register == biz.income, "each tick adds the business's income")
	biz._process(biz.tick)
	_check(biz.register == biz.income * 2, "the next tick adds the income again")
	biz.restore(true, 150)
	biz.use(null)
	_check(state.cash == 160 and biz.register == 0, "collecting pays the register once and empties it")
	biz.use(null)
	_check(state.cash == 160, "an empty register pays nothing")
	biz.restore(false, 500)
	_check(not biz.owned and biz.register == 0, "a business restored as not owned has an empty register")
	state.cash = saved[0]
	state.owned = saved[1]
	state.milestones = saved[2]
	biz.free()
	_finished.append("business")

func _test_card_table() -> void:
	# #45: the card game's pay, heat, cooldown and "too hot" refusal.
	var state: Node = root.get_node("GameState")
	var saved := [state.cash, state.heat, state.hands_won, state.hands_lost]
	var fake_player := GDScript.new()
	fake_player.source_code = "extends Node\nvar carrying := \"\"\nvar frozen := false\n"
	fake_player.reload()
	var fake_hud := GDScript.new()
	fake_hud.source_code = "extends Node\nvar cb := Callable()\nfunc start_timing(c: Callable) -> void:\n\tcb = c\n"
	fake_hud.reload()
	var player: Node = fake_player.new()
	var hud: Node = fake_hud.new()
	hud.add_to_group("hud")
	var table: Node3D = load("res://scripts/card_table.gd").new()
	for n in [player, hud, table]:
		root.add_child(n)
	await process_frame
	state._bust_grace = 0.0
	state.cash = 0
	state.heat = 0.0
	state.hands_won = 0
	state.hands_lost = 0
	table.use(player)
	_check(player.frozen and not hud.cb.is_null(), "the card game starts and holds the player")
	hud.cb.call(true, false)
	_check(state.cash == 55 and state.heat == table.HEAT_WIN and state.hands_won == 1 and not player.frozen,
		"a normal hit pays $55, adds the win heat and frees the player")
	hud.cb = Callable()
	table.use(player)
	_check(hud.cb.is_null() and not player.frozen and "Waiting" in table.prompt(player), "no new game during the cooldown")
	table._process(table.COOLDOWN + 0.1)
	state.heat = 0.0
	table.use(player)
	hud.cb.call(false, false)
	_check(state.cash == 55 and state.heat == table.HEAT_LOSE and state.hands_lost == 1 and not player.frozen,
		"a miss pays nothing, adds the loss heat and counts a lost hand")
	table._process(table.COOLDOWN + 0.1)
	state.heat = 0.0
	table.use(player)
	hud.cb.call(true, true)
	_check(state.cash == 145 and state.hands_won == 2, "a perfect hit pays $90")
	table._process(table.COOLDOWN + 0.1)
	state.heat = 55.0
	hud.cb = Callable()
	table.use(player)
	_check(hud.cb.is_null() and not player.frozen and "Too hot" in table.prompt(player), "no card game while Wanted")
	state.cash = saved[0]
	state.heat = saved[1]
	state.hands_won = saved[2]
	state.hands_lost = saved[3]
	for n in [player, hud, table]:
		n.free()
	_finished.append("card_table")

func _test_car_fence() -> void:
	# #46: a car is robbed once until it respawns, full hands take nothing, and the fence pays its list.
	var state: Node = root.get_node("GameState")
	var saved := [state.cash, state.heat, state.cars_hit, state.goods_sold]
	var fake := GDScript.new()
	fake.source_code = "extends Node\nvar carrying := \"\"\nfunc carry(item: String, _other: Variant = null) -> void:\n\tcarrying = item\n"
	fake.reload()
	var player: Node = fake.new()
	var car: Node3D = load("res://scripts/car_target.gd").new()
	var fence: Node3D = load("res://scripts/fence.gd").new()
	for n in [player, car, fence]:
		root.add_child(n)
	await process_frame
	state.heat = 0.0
	state.cars_hit = 0
	player.carrying = "pager"
	car.use(player)
	_check(player.carrying == "pager" and state.cars_hit == 0 and state.heat == 0.0 and car.prompt(player).begins_with("Hands full"),
		"with full hands a car gives nothing and keeps what you carry")
	player.carrying = ""
	var paint: Color = car.marker.mesh.material.albedo_color
	car.use(player)
	var item: String = player.carrying
	_check(item != "" and state.cars_hit == 1 and state.heat == car.HEAT, "a break-in gives an item and adds heat")
	player.carrying = ""
	car.use(player)
	_check(player.carrying == "" and state.cars_hit == 1 and state.heat == car.HEAT and car.prompt(player) == "",
		"a looted car can't be robbed again")
	car._process(car.RESPAWN - 1.0)
	car.use(player)
	_check(player.carrying == "", "a looted car stays empty until it respawns")
	car._process(1.5)
	_check(car.marker.mesh.material.albedo_color == paint, "a respawned car gets its own paint back")
	car.use(player)
	_check(player.carrying != "" and state.cars_hit == 2, "a respawned car can be robbed again")
	var prices: Dictionary = fence.PRICES.duplicate()
	prices["gold bar"] = 80  # anything not on the list
	var paid_ok := true
	for it in prices:
		player.carrying = it
		var before: int = state.cash
		fence.use(player)
		var expect: int = prices[it] * (2 if it == fence.wanted() else 1)  # #52: the wanted item pays double
		if state.cash - before != expect or player.carrying != "":
			paid_ok = false
			printerr("  the fence paid $%d for %s" % [state.cash - before, it])
	_check(paid_ok, "the fence pays its listed price (double for the wanted item) and $80 for anything else")
	_check(car.LOOT.all(func(it): return fence.PRICES.has(it)), "the fence lists a price for everything a car can give")
	state.cash = saved[0]
	state.heat = saved[1]
	state.cars_hit = saved[2]
	state.goods_sold = saved[3]
	for n in [player, car, fence]:
		n.free()
	_finished.append("car_fence")

func _test_cop_count() -> void:
	# #47: the director keeps 0, 0, 2 or 4 cops by heat level and sends the farthest away first.
	# Sent away is dismiss(): when each one goes, out of sight, is tested in test_cops_m1.gd.
	var state: Node = root.get_node("GameState")
	var saved_heat: float = state.heat
	var director: Node = load("res://scripts/cop_director.gd").new()
	var player := CharacterBody3D.new()
	var city := Node3D.new()
	for n in [director, player, city]:
		root.add_child(n)
	director.player = player
	director.city = city
	var made: Array[Node3D] = []
	var make_cops := func(dists: Array) -> Array:
		var out := []
		for d in dists:
			var cop: Node3D = load("res://scripts/cop.gd").new()
			cop.target = player
			cop.position = Vector3(d, 0, 0)
			root.add_child(cop)
			cop.set_physics_process(false)
			out.append(cop)
			made.append(cop)
		return out
	var gone := func(cops: Array) -> Array:
		return cops.filter(func(c): return c.dismissed)
	var clear := func():
		for c in made:
			if c.is_in_group("cops"):
				c.remove_from_group("cops")
	state.heat = 30.0  # level 1
	var cops: Array = make_cops.call([10, 20, 30])
	director._physics_process(1.1)
	_check(gone.call(cops).size() == 3, "at heat level 1 every cop is sent away")
	clear.call()
	state.heat = 55.0  # level 2
	cops = make_cops.call([20, 40, 10, 30])
	director._physics_process(1.1)
	var sent: Array = gone.call(cops)
	_check(sent.size() == 2 and cops[1] in sent and cops[3] in sent, "at heat level 2 the two farthest of four cops are sent away")
	clear.call()
	state.heat = 80.0  # level 3
	cops = make_cops.call([10, 20, 30, 40])
	director._physics_process(1.1)
	_check(gone.call(cops).is_empty(), "at heat level 3 four cops all stay")
	clear.call()
	cops = make_cops.call([10])
	director._physics_process(1.1)
	_check(get_nodes_in_group("cops").size() == 1 and city.get_child_count() == 0, "with no street data yet, no cop is brought in")
	clear.call()
	state.heat = saved_heat
	for c in made:
		c.free()
	for n in [director, player, city]:
		n.free()
	_finished.append("cop_count")

func _test_pizzeria() -> void:
	# #49: a third business, the pizzeria, is saved, pointed to after the laundromat, and listed at the end.
	var MainScript = load("res://scripts/main.gd")
	var Waypoint = load("res://scripts/waypoint.gd")
	_check("pizzeria" in load("res://scripts/catalog/businesses.gd").ids(), "the pizzeria is one of the businesses")
	var three := {"bodega": {"owned": true, "register": 10}, "laundromat": {"owned": true, "register": 20}, "pizzeria": {"owned": true, "register": 300}}
	_check(MainScript.saved_businesses({"businesses": three}) == three, "the pizzeria comes back from a save")
	var two := {"bodega": {"owned": true, "register": 10}, "laundromat": {"owned": false, "register": 0}}
	_check(MainScript.saved_businesses({"businesses": two}) == two, "a save from before the pizzeria still loads")
	var three_biz := func(laundry_owned: bool, pizza: Dictionary) -> Array:
		return [{"id": "bodega", "owned": true, "price": 600, "register": 0},
			{"id": "laundromat", "owned": laundry_owned, "price": 1500, "register": 0}, pizza.merged({"id": "pizzeria"})]
	var pizza_for_sale := {"owned": false, "price": 2500, "register": 0}
	_check(Waypoint.choose("", 2600, three_biz.call(true, pizza_for_sale)) == "pizzeria", "with the laundromat owned and the cash, the arrow points to the pizzeria")
	_check(Waypoint.choose("", 2400, three_biz.call(true, pizza_for_sale)) == "", "without the cash, the pizzeria is not suggested")
	_check(Waypoint.choose("", 5000, three_biz.call(false, pizza_for_sale)) == "laundromat", "the laundromat comes before the pizzeria")
	_check(Waypoint.choose("", 0, three_biz.call(true, {"owned": true, "price": 2500, "register": 150})) == "pizzeria", "an owned pizzeria with takings is worth collecting")
	_check(Waypoint.choose("pager", 9000, three_biz.call(true, pizza_for_sale)) == "fence", "goods still go to the fence first")
	var state: Node = root.get_node("GameState")
	var saved_owned: Dictionary = state.owned.duplicate()
	state.owned = {"bodega": true, "pizzeria": true}
	var results: CanvasLayer = load("res://scripts/results.gd").new()
	results._build()
	results.record = false
	_check("Owned  Tres Lunas Grocery, Pizzeria Zagarella" in results.summary(), "the results screen lists the businesses owned")
	state.owned = {}
	_check("Owned  none" in results.summary(), "a run with no business says so")
	state.owned = saved_owned
	results.free()
	var biz: Node3D = load("res://scripts/business.gd").new()
	biz.sidewalk_sign = "SLICE $1"
	root.add_child(biz)
	var boards := biz.find_children("*", "Label3D", true, false).filter(func(l): return l.text == "SLICE $1")
	_check(not boards.is_empty(), "a business can put a board on the sidewalk")
	biz.free()
	var plain: Node3D = load("res://scripts/business.gd").new()
	root.add_child(plain)
	_check(plain.find_children("*", "Label3D", true, false).all(func(l): return l.text != "SLICE $1"), "a business without a board text has no board")
	plain.free()
	_finished.append("pizzeria")

func _test_car_alarm() -> void:
	# #50: some parked cars have alarms: better loot and much more heat.
	var CarTargetScript = load("res://scripts/car_target.gd")
	var picks: Array = CarTargetScript.alarms_for(777, 400)
	_check(picks == CarTargetScript.alarms_for(777, 400), "alarm cars depend only on the run seed")
	var share := picks.count(true) / 400.0
	_check(share > 0.17 and share < 0.33, "about one car in four has an alarm (%.2f)" % share)
	_check(CarTargetScript.alarms_for(777, 3) == picks.slice(0, 3), "the first cars get the same alarms however many there are")
	var state: Node = root.get_node("GameState")
	var saved := [state.heat, state.cars_hit]
	var fake := GDScript.new()
	fake.source_code = "extends Node\nvar carrying := \"\"\nfunc carry(item: String, _other: Variant = null) -> void:\n\tcarrying = item\n"
	fake.reload()
	var player: Node = fake.new()
	var car: Node3D = CarTargetScript.new()
	root.add_child(player)
	root.add_child(car)
	await process_frame
	car.alarm = true
	_check("alarm" in car.prompt(player), "an alarm car's prompt warns about the alarm")
	var items := {}
	for i in 30:
		state.heat = 0.0
		player.carrying = ""
		car.looted = false
		car.use(player)
		items[player.carrying] = true
	_check(state.heat == car.ALARM_HEAT, "an alarm car adds the alarm heat")
	_check(items.keys().all(func(it): return it in car.ALARM_LOOT), "an alarm car only gives the pricey goods (%s)" % ", ".join(items.keys()))
	var fence_prices: Dictionary = load("res://scripts/fence.gd").PRICES
	var cheapest_alarm: int = car.ALARM_LOOT.map(func(it): return fence_prices[it]).min()
	_check(car.LOOT.filter(func(it): return not it in car.ALARM_LOOT).all(func(it): return fence_prices[it] < cheapest_alarm), "alarm loot is worth more than the rest")
	car._process(car.RESPAWN + 1.0)
	_check(car.alarm and not car.looted, "a respawned alarm car still has its alarm")
	car.alarm = false
	state.heat = 0.0
	player.carrying = ""
	car.use(player)
	_check(state.heat == car.HEAT and not ("alarm" in car.prompt(player)), "a car without an alarm adds the usual heat")
	state.heat = saved[0]
	state.cars_hit = saved[1]
	player.free()
	car.free()
	_finished.append("car_alarm")

func _test_lay_low() -> void:
	# #51: standing in a business you own cools heat fast, unless a cop is close.
	var state: Node = root.get_node("GameState")
	var saved := [state.heat, state.cash, state.owned.duplicate()]
	var biz: Node3D = load("res://scripts/business.gd").new()
	root.add_child(biz)
	await process_frame
	var here := Vector3.ZERO
	state.heat = 60.0
	_check(not biz.lay_low(1.0, here, []) and state.heat == 60.0, "a business you don't own is no hideout")
	biz.restore(true, 0)
	_check(biz.lay_low(1.0, here, []) and is_equal_approx(state.heat, 60.0 - biz.LAY_LOW_RATE), "laying low in your business cools heat at the lay-low rate")
	_check(biz.LAY_LOW_RATE >= state.HEAT_DECAY_PER_SEC * 4.0, "laying low is at least four times the normal cooling")
	var near_cop := Node3D.new()
	near_cop.position = Vector3(10, 0, 0)
	var far_cop := Node3D.new()
	far_cop.position = Vector3(20, 0, 0)
	var before: float = state.heat
	_check(not biz.lay_low(1.0, here, [near_cop]) and state.heat == before, "a cop within 15 m stops you laying low")
	_check(biz.lay_low(1.0, here, [far_cop]) and state.heat < before, "a cop 20 m away doesn't")
	state.heat = 1.0
	biz.lay_low(5.0, here, [])
	_check(state.heat == 0.0, "laying low never takes heat below zero")
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar carrying := \"\"\n"
	fake.reload()
	var player: Node3D = fake.new()
	root.add_child(player)
	state.heat = 40.0
	_check("laying low" in biz.prompt(player).to_lower(), "the prompt says when you are laying low")
	near_cop.add_to_group("cops")
	root.add_child(near_cop)
	_check("cops too close" in biz.prompt(player).to_lower(), "the prompt says when cops are too close")
	near_cop.remove_from_group("cops")
	state.heat = 0.0
	_check(not ("laying low" in biz.prompt(player).to_lower()), "with no heat there is nothing to cool")
	state.heat = saved[0]
	state.cash = saved[1]
	state.owned = saved[2]
	for n in [biz, near_cop, far_cop, player]:
		n.free()
	_finished.append("lay_low")

func _test_fence_wanted() -> void:
	# #52: the fence asks for one item at a time and pays double for it.
	var FenceScript = load("res://scripts/fence.gd")
	_check(FenceScript.wanted_for(4242, 3) == FenceScript.wanted_for(4242, 3), "the wanted item depends only on the seed and the time slot")
	var seen := {}
	var all_listed := true
	var repeats := 0
	for slot in 40:
		var it: String = FenceScript.wanted_for(99, slot)
		seen[it] = true
		all_listed = all_listed and FenceScript.PRICES.has(it)
		if slot > 0 and it == FenceScript.wanted_for(99, slot - 1):
			repeats += 1
	_check(all_listed, "the fence only asks for goods it buys")
	_check(seen.size() == FenceScript.PRICES.size(), "over a long run every item gets asked for (%d of %d)" % [seen.size(), FenceScript.PRICES.size()])
	_check(repeats == 0, "the wanted item changes when the slot changes")
	var state: Node = root.get_node("GameState")
	var saved := [state.cash, state.elapsed, state.run_seed, state.goods_sold]
	var fake := GDScript.new()
	fake.source_code = "extends Node\nvar carrying := \"\"\nfunc carry(item: String, _other: Variant = null) -> void:\n\tcarrying = item\n"
	fake.reload()
	var player: Node = fake.new()
	var fence: Node3D = FenceScript.new()
	root.add_child(player)
	root.add_child(fence)
	await process_frame
	state.run_seed = 99
	state.elapsed = 10.0
	var want: String = fence.wanted()
	_check(want == FenceScript.wanted_for(99, 0), "in the first slot the fence wants the slot-0 item")
	_check(want in fence.prompt(player), "empty-handed, the fence says what it wants")
	player.carrying = want
	_check("wanted" in fence.prompt(player), "carrying the wanted item, the prompt says so")
	var before: int = state.cash
	fence.use(player)
	_check(state.cash - before == FenceScript.PRICES[want] * 2, "the wanted item sells for double")
	var other: String = FenceScript.PRICES.keys().filter(func(k): return k != want)[0]
	player.carrying = other
	before = state.cash
	fence.use(player)
	_check(state.cash - before == FenceScript.PRICES[other], "other goods sell at the usual price")
	var told: Array[String] = []
	var listen := func(t: String):
		if "fence" in t.to_lower():
			told.append(t)
	state.toast.connect(listen)
	fence._process(0.1)
	_check(told.is_empty(), "no toast while the wanted item stays the same")
	state.elapsed = fence.WANTED_EVERY + 1.0
	fence._process(0.1)
	_check(told.size() == 1 and FenceScript.wanted_for(99, 1) in told[0], "a toast names the new wanted item when it changes")
	state.toast.disconnect(listen)
	state.cash = saved[0]
	state.elapsed = saved[1]
	state.run_seed = saved[2]
	state.goods_sold = saved[3]
	player.free()
	fence.free()
	_finished.append("fence_wanted")

func _test_pedestrians() -> void:
	# #53: people walk the sidewalks, turn back at street ends and walls, and follow the player around.
	var Ped = load("res://scripts/pedestrian.gd")
	var a := Vector2(0, 0)
	var b := Vector2(20, 0)
	var p: Vector2 = Ped.sidewalk_point(a, b, 5.0, 6.0, 1.0)
	_check(p.is_equal_approx(Vector2(5, 6.0 + Ped.CURB)), "the sidewalk runs the curb distance outside the street edge (%s)" % p)
	_check(Ped.sidewalk_point(a, b, 5.0, 6.0, -1.0).is_equal_approx(Vector2(5, -6.0 - Ped.CURB)), "the other side of the street mirrors it")
	var walker: Node3D = Ped.new()
	walker.start(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)]), 5.0, 0, 1.0, 1)
	walker.advance(12.0)
	_check(walker._seg == 1 and is_equal_approx(walker._t, 2.0), "walking carries on round the corner onto the next stretch")
	walker.advance(20.0)
	_check(walker._dir == -1 and walker._seg == 1, "at the end of the street the walker turns back")
	walker.open_check = func(q: Vector2) -> bool: return not (q.x < 5.0 and q.y < 6.0)  # a building on the second stretch
	walker.start(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)]), 5.0, 0, 1.0, 1)
	walker.advance(12.0)
	_check(walker._seg == 0 and walker._dir == -1, "a stretch that runs into a building turns the walker back")
	# A building across the middle of a stretch: the walker turns back before reaching it.
	var stroller: Node3D = Ped.new()
	stroller.open_check = func(q: Vector2) -> bool: return q.x < 8.0 or q.x > 12.0
	stroller.start(PackedVector2Array([Vector2(0, 0), Vector2(20, 0)]), 5.0, 0, 1.0, 1)
	var furthest := 0.0
	var turned := false
	for i in 300:
		stroller.advance(0.1)
		furthest = maxf(furthest, stroller.position.x)
		turned = turned or stroller._dir == -1
	_check(turned and furthest < 8.0, "a walker turns back before a building in the middle of a stretch (got to x=%.1f)" % furthest)
	stroller.free()
	var ahead: Vector3 = Vector3(walker.position.x, 0, walker.position.z) + walker.heading3() * 0.8
	_check(walker.blocked_by(ahead) and not walker.blocked_by(ahead + walker.heading3() * 5.0) and not walker.blocked_by(walker.position - walker.heading3() * 0.8),
		"a walker stops only for someone right in front")
	walker.free()
	var net := [{"pts": PackedVector2Array([Vector2(0, 0), Vector2(200, 0)]), "w": 10.0}]
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var ok := true
	for i in 30:
		var spot: Dictionary = Ped.pick_spot(net, Vector2(0, 20), rng, 40.0, 90.0)
		var mid: Vector2 = Ped.sidewalk_point(spot.pts[spot.seg], spot.pts[spot.seg + 1], spot.t, spot.w * 0.5, spot.side)
		var d: float = mid.distance_to(Vector2(0, 20))
		ok = ok and d >= 40.0 and d <= 90.0
	_check(ok, "new walkers start 40-90 m from the player")
	_check(Ped.pick_spot(net, Vector2(0, 1000), rng, 40.0, 90.0).is_empty(), "with no street in range there is no spot")
	_finished.append("pedestrians")

func _test_day_night() -> void:
	# #54: an 8-minute day: dusk, night with less heat from crimes, then dawn.
	var DayNight = load("res://scripts/day_night.gd")
	var c: float = DayNight.CYCLE
	_check(DayNight.phase(0.0) == "day" and DayNight.darkness(0.0) == 0.0, "a run starts in daylight")
	_check(DayNight.phase(c * 0.55) == "dusk" and DayNight.darkness(c * 0.55) > 0.0 and DayNight.darkness(c * 0.55) < 1.0, "dusk is part way dark")
	_check(DayNight.phase(c * 0.7) == "night" and DayNight.darkness(c * 0.7) == 1.0, "night is fully dark")
	_check(DayNight.phase(c * 0.95) == "dawn" and DayNight.darkness(c * 0.95) < 1.0, "dawn brightens")
	_check(DayNight.darkness(c * 1.2) == DayNight.darkness(c * 0.2), "the day repeats")
	var smooth := true
	for i in 480:
		if absf(DayNight.darkness(c * (i + 1) / 480.0) - DayNight.darkness(c * i / 480.0)) > 0.05:
			smooth = false
	_check(smooth, "the light changes smoothly, with no jumps")
	var gs := _state()
	gs.heat_scale = DayNight.NIGHT_HEAT
	gs.add_heat(20.0)
	_check(is_equal_approx(gs.heat, 20.0 * DayNight.NIGHT_HEAT), "at night crimes add less heat")
	gs.heat_scale = 1.0
	gs.add_heat(10.0)
	_check(is_equal_approx(gs.heat, 20.0 * DayNight.NIGHT_HEAT + 10.0), "by day crimes add their full heat")
	gs.free()
	var state: Node = root.get_node("GameState")
	var saved := [state.elapsed, state.heat_scale]
	var env := Environment.new()
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.8
	var facade := ShaderMaterial.new()
	facade.shader = load("res://shaders/facade.gdshader")
	var dn: Node = DayNight.new()
	dn.setup(sun, env, facade)
	root.add_child(dn)
	var told: Array[String] = []
	var listen := func(t: String): told.append(t)
	state.toast.connect(listen)
	state.elapsed = 10.0
	dn._process(0.0)
	var day_sun: float = sun.light_energy
	var day_amb: float = env.ambient_light_energy
	_check(state.heat_scale == 1.0 and facade.get_shader_parameter("night") == 0.0, "by day: full heat and dark upper windows")
	state.elapsed = c * 0.7
	dn._process(0.0)
	_check(sun.light_energy < day_sun * 0.5 and env.ambient_light_energy * DayNight.NIGHT_SKY_MAT < day_amb and sun.light_energy > 0.0, "at night the sun dims but the street stays lit")
	_check(facade.get_shader_parameter("night") == 1.0 and state.heat_scale == DayNight.NIGHT_HEAT, "at night windows light up and crimes draw less heat")
	_check(told.size() == 1 and "evening" in told[0].to_lower(), "nightfall is announced once")
	dn._process(0.0)
	_check(told.size() == 1, "and not again while it stays night")
	state.elapsed = c + 10.0  # the same moment of the day, with the sun as open
	dn._process(0.0)
	_check(is_equal_approx(sun.light_energy, day_sun) and state.heat_scale == 1.0 and told.size() == 2, "morning puts the light and heat back and is announced")
	state.toast.disconnect(listen)
	state.elapsed = saved[0]
	state.heat_scale = saved[1]
	dn.free()
	sun.free()
	_finished.append("day_night")

func _test_courier() -> void:
	# Package runs: pay and time by distance, one run at a time, late or busted loses it.
	var Courier = load("res://scripts/courier.gd")
	_check(Courier.pay_for(Courier.MIN_DIST) == 120 and Courier.pay_for(Courier.MAX_DIST) == 200, "a run pays $120 at 120 m and $200 at 300 m")
	_check(Courier.pay_for(210.0) > 120 and Courier.pay_for(210.0) < 200 and Courier.pay_for(999.0) == 200, "pay grows with distance and stops at $200")
	var fair := true
	for d in [120.0, 200.0, 300.0]:
		var sprint: float = d * 1.4 / 8.0  # round the blocks at sprint speed
		var walk: float = d * 1.4 / 4.5
		fair = fair and Courier.time_for(d) >= sprint + 10.0 and Courier.time_for(d) < walk
	_check(fair, "a sprint makes the drop with time to spare, a stroll doesn't")
	var spots := [Vector2(50, 0), Vector2(0, 150), Vector2(400, 0)]
	var rng := RandomNumberGenerator.new()
	var all_mid := true
	for i in 10:
		all_mid = all_mid and Courier.pick_drop(Vector2.ZERO, spots, rng) == Vector2(0, 150)
	_check(all_mid, "the drop-off is always 120 to 300 m from the contact")
	_check(Courier.pick_drop(Vector2.ZERO, [Vector2(10, 0)], rng) == null, "no drop-off in range: no run")
	# A package run is the job "delivery": saved mid-run it is dropped on load, with a
	# notice; the cooldown and the deliveries come back.
	var gs := _state()
	gs.job = {"id": "delivery", "step": 0, "left": 33.0, "places": [[12.5, -40.0]], "pay": 150, "held": 0.0, "downs": 0, "package": true}
	gs.job_wait = {"delivery": 20.0}
	gs.deliveries = 4
	var gs2 := _state()
	gs2.load_save(JSON.parse_string(JSON.stringify(gs.to_save())))
	_check(gs2.job.is_empty() and gs2.dropped_job == "delivery" and gs2.queued_toast == gs2.JOB_DROPPED_NOTICE
		and gs2.deliveries == 4 and gs2.job_wait == {"delivery": 20.0},
		"a run saved mid-job comes back with no job and the notice; the cooldown and deliveries come back")
	gs2.queued_toast = ""
	gs2.load_save({"package": {"x": 1, "z": 2, "left": 5, "pay": 150}, "deliveries": "lots"})
	_check(gs2.job.is_empty() and gs2.dropped_job == "delivery" and gs2.deliveries == 0, "a package run in a save from before jobs is dropped the same way")
	gs2.queued_toast = ""
	gs2.load_save({"job": "nonsense", "job_wait": {"delivery": "soon", "other": -3}})
	_check(gs2.job.is_empty() and gs2.dropped_job == "" and gs2.queued_toast == "" and gs2.job_wait.is_empty(), "bad job fields in a save load as none")
	gs2.load_save(gs.to_save())
	gs2.reset()
	_check(gs2.job.is_empty() and gs2.deliveries == 0 and gs2.job_wait.is_empty() and gs2.dropped_job == "", "a new run starts with no job")
	gs.free()
	gs2.free()
	# The contact and the job runner, on the real GameState.
	var state: Node = root.get_node("GameState")
	var saved := [state.cash, state.heat, state.job, state.deliveries, state.job_wait, state.heat_scale, state.busts, state.contacts_met.duplicate(), state.jobs_done.duplicate(), state.rep]
	state.cash = 0
	state.heat = 0.0
	state.job = {}
	state.deliveries = 0
	state.job_wait = {}
	state.heat_scale = 1.0
	state.contacts_met = []
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar carrying := \"\"\n"
	fake.reload()
	var player: Node3D = fake.new()
	player.add_to_group("player")
	root.add_child(player)
	var courier: Node3D = Courier.new()
	courier.drops = [Vector2(0, 200)]
	var runner: Node = load("res://scripts/jobs/job_runner.gd").new()
	runner.resolve = func(place: String, _job: Dictionary, from: Vector2):
		return courier.next_drop(from) if place == "@drop" else Vector2(courier.global_position.x, courier.global_position.z)
	courier.runner = runner
	root.add_child(runner)
	root.add_child(courier)
	await process_frame
	var told: Array[String] = []
	var listen := func(t: String): told.append(t)
	state.toast.connect(listen)
	var away := Vector3(0, 0, 50)  # where the player stands between checks, nowhere near the drop-off
	_check("talk to lenny" in courier.prompt(player).to_lower(), "the courier is a contact you talk to: " + courier.prompt(player))
	courier.use(player)
	_check(state.job.is_empty() and told.any(func(t): return t.begins_with("Lenny")) and state.contacts_met.has("lenny"),
		"talking greets you, adds Lenny to the contacts met and starts nothing yet")
	_check("take the job" in courier.prompt(player).to_lower() and "$120 to $200" in courier.prompt(player), "then he offers the package run: " + courier.prompt(player))
	courier.use(player)
	var pay: int = Courier.pay_for(200.0)
	_check(state.job.get("id") == "delivery" and state.job.get("pay") == pay and is_equal_approx(state.job.get("left"), Courier.time_for(200.0)),
		"taking it starts the delivery job to the drop-off, with the run's pay and time")
	_check(state.heat > 0.0 and state.heat <= Courier.PICKUP_HEAT, "a pickup adds a little heat (%.1f)" % state.heat)
	_check(runner.marker.visible and Vector2(runner.marker.global_position.x, runner.marker.global_position.z).is_equal_approx(Vector2(0, 200)),
		"the drop-off shows up where the run says")
	_check(told.any(func(t): return "200 m" in t), "a toast names how far the drop-off is")
	var first: Dictionary = state.job.duplicate()
	courier.use(player)
	courier.use(player)
	_check(state.job == first, "one run at a time")
	_check("s left" in courier.prompt(player), "while it's on, the courier says what's left: " + courier.prompt(player))
	runner.tick(0.0, away, false)
	_check(not state.job.is_empty(), "away from the drop-off the run goes on")
	runner.tick(0.0, Vector3(1, 0, 199), false)
	_check(state.cash == pay and state.deliveries == 1 and state.job.is_empty() and not runner.marker.visible and state.jobs_done.has("delivery"),
		"reaching the drop-off pays $%d, counts the delivery and ends the run" % pay)
	runner.tick(0.0, Vector3(1, 0, 199), false)
	runner._finish()
	_check(state.cash == pay and state.deliveries == 1, "paid once")
	courier.use(player)
	courier.use(player)
	_check(state.job.is_empty() and "come back" in courier.prompt(player).to_lower(), "the contact waits out a cooldown between runs")
	runner.tick(Courier.COOLDOWN + 0.1, away, false)
	courier.use(player)
	courier.use(player)
	_check(not state.job.is_empty(), "after the cooldown there is another run (repeatable, though done once)")
	runner.tick(Courier.time_for(200.0) + 0.1, away, false)
	_check(state.job.is_empty() and state.cash == pay and state.deliveries == 1 and told.any(func(t): return t.begins_with("Too slow")),
		"running out of time loses the package, with no pay")
	state.job_wait = {}
	courier.use(player)
	courier.use(player)
	state.bust()
	_check(state.job.is_empty() and state.deliveries == 1 and told.has("The cops took the package."), "a bust loses the package")
	state._bust_grace = 0.0
	state.job_wait = {}
	courier.use(player)
	courier.body_exited.emit(player)
	courier.use(player)
	_check(state.job.is_empty() and courier.offered == "delivery", "walking away passes on the offer; the next talk offers it again")
	courier.decline()
	state.heat = 60.0
	courier.use(player)
	courier.use(player)
	_check(state.job.is_empty() and "cops" in courier.prompt(player).to_lower(), "no package for someone the cops are after")
	state.heat = 0.0
	# The HUD shows the objective and the time left, and the results count deliveries.
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	root.add_child(hud)
	hud._process(0.0)
	_check(not hud.job_label.visible, "no job: no objective line")
	state.job = {"id": "delivery", "step": 0, "left": 42.4, "places": [[0.0, 200.0]], "pay": pay, "held": 0.0, "downs": 0, "package": true}
	hud._process(0.0)
	_check(hud.job_label.visible and "0:42" in hud.job_label.text and "DELIVER" in hud.job_label.text, "the HUD shows the objective and the time left (%s)" % hud.job_label.text)
	state.job = {}
	hud.free()
	state.deliveries = 3
	var results: CanvasLayer = load("res://scripts/results.gd").new()
	results._build()
	results.record = false
	_check("Deliveries  3" in results.summary(), "the results screen counts deliveries")
	results.free()
	state.toast.disconnect(listen)
	state.cash = saved[0]
	state.heat = saved[1]
	state.job = saved[2]
	state.deliveries = saved[3]
	state.job_wait = saved[4]
	state.heat_scale = saved[5]
	state.busts = saved[6]
	state.contacts_met = saved[7]
	state.jobs_done = saved[8]
	state.rep = saved[9]
	courier.free()
	runner.free()
	player.free()
	_finished.append("courier")

func _test_movement_feel() -> void:
	# The player speeds up and slows down over a moment instead of snapping, the same
	# top speeds as before (cops and the chase are balanced around them).
	var P = load("res://scripts/player.gd")
	var dt := 1.0 / 60.0
	var p = P.new()
	_check(p.walk_speed == 4.5 and p.sprint_speed == 8.0, "walk and sprint speeds are unchanged")
	var v := Vector2.ZERO
	var walk := Vector2(0, -p.walk_speed)
	v = P.approach_velocity(v, walk, p.ground_accel, p.ground_decel, dt)
	_check(v.length() > 0.0 and v.length() < p.walk_speed * 0.5, "the first frame of walking is not yet full speed (%.2f)" % v.length())
	for i in 15:
		v = P.approach_velocity(v, walk, p.ground_accel, p.ground_decel, dt)
	_check(v.is_equal_approx(walk), "full walking speed within a quarter second")
	v = Vector2(0, p.sprint_speed)
	v = P.approach_velocity(v, Vector2.ZERO, p.ground_accel, p.ground_decel, dt)
	_check(v.length() > p.sprint_speed * 0.8, "letting go of a sprint doesn't stop dead (%.2f)" % v.length())
	for i in 30:
		v = P.approach_velocity(v, Vector2.ZERO, p.ground_accel, p.ground_decel, dt)
	_check(v == Vector2.ZERO, "a sprint comes to a stop within half a second")
	p.free()
	# The right stick: nothing inside the dead zone, no jump at its edge, fine aim at
	# half deflection, full turning speed at the rim.
	_check(P.stick_look(Vector2(0.1, 0.05)) == Vector2.ZERO, "a resting stick doesn't turn the camera")
	_check(P.stick_look(Vector2(0.17, 0)).length() < 0.01, "the look starts from nothing just past the dead zone")
	var half: Vector2 = P.stick_look(Vector2(0.5, 0))
	_check(half.x > 0.0 and half.x < 0.3, "half a push turns slowly, for aiming (%.2f)" % half.x)
	_check(is_equal_approx(P.stick_look(Vector2(0, -1)).y, -1.0), "a full push turns at full speed")
	# The camera pulls in at once when something blocks it, and eases back out.
	_check(P.arm_distance(4.5, 1.0, dt) == 1.0, "the camera pulls in at once")
	var out: float = P.arm_distance(1.0, 4.5, dt)
	_check(out > 1.0 and out < 1.5, "the camera eases back out (%.2f after one frame)" % out)
	# A wall beside the camera's arm, at a shallow angle: the camera keeps clear of it.
	var wall := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1, 6, 30)
	cs.shape = box
	wall.add_child(cs)
	wall.position = Vector3(-1.3, 3, 0)  # its face is the plane x = -0.8
	var floor_cs := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(30, 1, 30)
	floor_cs.shape = slab
	floor_cs.position = Vector3(1.3, -3.5, 0)  # the floor's top is the plane y = 0
	wall.add_child(floor_cs)
	root.add_child(wall)
	var player = P.new()
	root.add_child(player)
	player.global_position = Vector3(0, 0.05, 0)
	var arm := Vector3(-sin(0.2), 0, cos(0.2))  # the way the camera hangs back
	player.face_yaw(atan2(arm.x, arm.z))
	for i in 40:
		await physics_frame
	await process_frame
	var cam: Camera3D = root.get_viewport().get_camera_3d()
	var gap: float = cam.global_position.x - (-0.8)
	_check(gap >= 0.2, "the camera keeps at least 0.2 m off a wall at a shallow angle (%.2f m)" % gap)
	_check(cam.global_position.distance_to(player.global_position) > 1.5, "the camera still hangs back from the player")
	player.free()
	wall.free()
	await process_frame
	_finished.append("movement_feel")
## A walker on the y = 6.8 sidewalk of a 200 m street along x, starting at x and heading dir.
func _walker(Ped, x: float, dir: int) -> Node3D:
	var w: Node3D = Ped.new()
	root.add_child(w)
	w.start(PackedVector2Array([Vector2(-100, 0), Vector2(100, 0)]), 5.0, 0, 1.0, dir, x + 100.0)
	return w

func _test_witnesses() -> void:
	# People run from a break-in or a chase close by, and someone who saw a break-in adds a little heat.
	var Ped = load("res://scripts/pedestrian.gd")
	var state: Node = root.get_node("GameState")
	var saved := [state.heat, state.heat_scale, state.cars_hit]
	var near: Node3D = _walker(Ped, 4.0, -1)  # about 8 m from the origin
	var mid: Node3D = _walker(Ped, -9.0, 1)  # about 11 m
	var far: Node3D = _walker(Ped, 20.0, -1)  # about 21 m
	var seen: int = Ped.react_to_crime(self, Vector3.ZERO)
	_check(seen == 1, "only a walker within %d m of a break-in is a witness (got %d)" % [Ped.WITNESS_DIST, seen])
	_check(near.fleeing() and mid.fleeing() and not far.fleeing(), "walkers within %d m run, those farther stroll on" % Ped.SCARE_DIST)
	_check(near._dir == 1 and mid._dir == -1, "scared walkers turn to run away from the crime")
	var x0 := near.position.x
	near._physics_process(1.0)
	_check(is_equal_approx(near.position.x - x0, Ped.RUN_SPEED), "a scared walker runs (%.1f m in 1 s)" % (near.position.x - x0))
	for i in int(Ped.FLEE_TIME) + 1:
		near._physics_process(1.0)
	x0 = near.position.x
	near._physics_process(1.0)
	_check(not near.fleeing() and is_equal_approx(absf(near.position.x - x0), Ped.SPEED), "after a few seconds the walker strolls again")
	# Running never takes a walker through a building: it turns back short of it.
	var cornered: Node3D = _walker(Ped, 0.0, 1)
	cornered.open_check = func(q: Vector2) -> bool: return q.x < 8.0 or q.x > 12.0
	cornered.scare(Vector3(-5, 0, 6.8))
	var inside := false
	for i in 60:
		cornered._physics_process(0.05)
		inside = inside or (cornered.position.x >= 8.0 and cornered.position.x <= 12.0)
	_check(cornered.fleeing() and not inside and cornered.position.x < 8.0, "a running walker never goes into a building (x=%.1f)" % cornered.position.x)
	cornered.free()
	far.free()
	mid.free()
	# A break-in: witnesses add WITNESS_HEAT once, however many, scaled down at night.
	var fake := GDScript.new()
	fake.source_code = "extends Node\nvar carrying := \"\"\nfunc carry(item: String, _other: Variant = null) -> void:\n\tcarrying = item\n"
	fake.reload()
	var player: Node = fake.new()
	var car: Node3D = load("res://scripts/car_target.gd").new()
	root.add_child(player)
	root.add_child(car)
	await process_frame
	car.alarm = false
	var crowd: Node3D = _walker(Ped, -2.0, 1)
	var told: Array[String] = []
	var listen := func(t: String): told.append(t)
	state.toast.connect(listen)
	for scale in [1.0, 0.75]:
		state.heat = 0.0
		state.heat_scale = scale
		player.carrying = ""
		car.looted = false
		near.start(PackedVector2Array([Vector2(-100, 0), Vector2(100, 0)]), 5.0, 0, 1.0, 1, 104.0)
		car.use(player)
		_check(is_equal_approx(state.heat, (car.HEAT + Ped.WITNESS_HEAT) * scale),
			"a break-in two walkers saw adds %d heat once, x%.2f (got %.2f)" % [Ped.WITNESS_HEAT, scale, state.heat])
	_check(Ped.WITNESS_HEAT <= 5.0, "a witness adds at most 5 heat")
	_check(not told.is_empty() and "saw you" in told[-1], "the toast says someone saw the break-in")
	near.free()
	crowd.free()
	state.heat = 0.0
	state.heat_scale = 1.0
	player.carrying = ""
	car.looted = false
	car.use(player)
	_check(is_equal_approx(state.heat, car.HEAT) and not "saw you" in told[-1], "a break-in nobody saw adds the usual heat")
	state.toast.disconnect(listen)
	# A chase: walkers near a chased player run; with no chase they don't.
	var chaser := Node3D.new()
	var runner := Node3D.new()
	root.add_child(runner)
	runner.position = Vector3(3, 0, 6.8)
	var walker: Node3D = _walker(Ped, 0.0, 1)
	walker.player = runner
	state.heat = 0.0
	walker._physics_process(0.1)
	_check(not walker.fleeing(), "with no chase, walkers don't run")
	state.heat = 60.0
	walker._physics_process(0.6)
	_check(not walker.fleeing(), "heat alone, with no cop out, doesn't scare them")
	chaser.add_to_group("cops")
	root.add_child(chaser)
	walker._physics_process(0.6)
	_check(walker.fleeing() and walker._dir == -1, "walkers near a player the cops are chasing run away from them")
	walker.free()
	chaser.free()
	runner.free()
	state.heat = saved[0]
	state.heat_scale = saved[1]
	state.cars_hit = saved[2]
	player.free()
	car.free()
	_finished.append("witnesses")

func _test_street_lights() -> void:
	# Street lamps and car lights: placed at the curb, lit by day_night's darkness.
	var SL = load("res://scripts/street_lights.gd")
	var TC = load("res://scripts/traffic_car.gd")
	var DN = load("res://scripts/day_night.gd")
	var Sg = load("res://scripts/signs.gd")
	# A 10 m street along x; a building covers the north sidewalk (y < 0) from x 40 to 60.
	var samples := []
	for i in 7:
		samples.append({"p": Vector2(7.5 + i * 15.0, 0), "dir": Vector2.RIGHT, "w": 10.0})
	var open := func(p: Vector2) -> bool: return not (p.y < 0.0 and p.x > 40.0 and p.x < 60.0)
	var road := func(p: Vector2, margin: float) -> bool: return absf(p.y) < 5.0 + margin
	var spots: Array = SL.lamp_spots(samples, open, road, [Vector2(97.5, 5.5)])
	var ok := true
	for s in spots:
		ok = ok and is_equal_approx(absf(s.p.y), 5.0 + SL.CURB) and open.call(s.p) and not road.call(s.p, 0.0)
		ok = ok and is_equal_approx(s.to_road.y, -signf(s.p.y))
		for t in spots:
			ok = ok and (s == t or s.p.distance_to(t.p) >= SL.MIN_GAP)
	_check(ok and spots.size() >= 5, "lamps stand at the curb, off the road, out of buildings, spaced apart (%d)" % spots.size())
	_check(spots.all(func(s): return s.p.distance_to(Vector2(97.5, 5.5)) >= SL.AVOID), "no lamp stands on a sign post or a business")
	_check(spots.any(func(s): return s.p.y < 0.0) and spots.any(func(s): return s.p.y > 0.0), "lamps alternate sides of the street")
	var lamps: Node3D = SL.new()
	var who := Node3D.new()
	root.add_child(who)
	root.add_child(lamps)
	lamps.player = who
	lamps.build(spots)
	who.global_position = Vector3(50, 0, 0)
	SL.glow(1.0)
	lamps._update(true)
	var shown: Array = lamps._lights.filter(func(l): return l.visible)
	var near: Array = lamps.nearest(who.global_position, SL.REAL_LIGHTS)
	_check(shown.size() == mini(SL.REAL_LIGHTS, spots.size()) and SL.REAL_LIGHTS <= 6, "only the few lamps nearest the player get a real light")
	_check(shown.all(func(l): return near.has(l.global_position)), "and they hang at the nearest lamps")
	_check(SL._head_mat.emission_energy_multiplier > 1.0 and lamps.burning(), "at night the lamp heads glow")
	SL.glow(0.5)
	var half: float = SL._head_mat.emission_energy_multiplier
	SL.glow(0.0)
	lamps._update(true)
	_check(half > 0.0 and half < SL.HEAD_GLOW and SL._head_mat.emission_energy_multiplier == 0.0, "the lamps fade in at dusk and are off by day")
	_check(lamps._lights.all(func(l): return not l.visible) and not lamps.burning(), "by day no lamp light is drawn")
	SL.glow(1.0)
	lamps._update(false)  # back on before the retarget timer would have run out
	_check(lamps._lights.any(func(l): return l.visible), "real lights come straight back at nightfall")
	SL.glow(0.0)
	lamps._update(false)
	# Car lights: headlights at the front, tail lights at the back, shown only after dark.
	var m: ArrayMesh = TC.car_lights(AABB(Vector3(-1, 0, -2.4), Vector3(2, 1.5, 4.8)), TC.Cars.MODELS.sedan80)
	var head_z: float = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX][0].z
	var tail_z: float = m.surface_get_arrays(1)[Mesh.ARRAY_VERTEX][0].z
	_check(m.get_surface_count() == 3 and head_z > 2.0 and tail_z < -2.0, "headlights on the front, tail lights on the back, and a beam")
	var car: Node3D = TC.new()
	root.add_child(car)
	car.set_physics_process(false)
	TC.lights_on(0.0)
	_check(not car.light_mesh.visible, "car lights are off by day")
	TC.lights_on(1.0)
	_check(car.light_mesh.visible and TC.light_materials()[0].emission_energy_multiplier > 1.0, "car lights are on at night")
	# day_night drives the lamps, the car lights, the bloom and the sign plates.
	var plate := Label3D.new()
	plate.add_to_group("street_sign_text")
	root.add_child(plate)
	var env := Environment.new()
	var sun := DirectionalLight3D.new()
	var dn: Node = DN.new()
	dn.setup(sun, env, null)
	root.add_child(dn)
	dn.apply(1.0)
	_check(SL.lit == 1.0 and TC.lit == 1.0 and env.glow_enabled, "at night day_night lights the lamps and cars, with bloom")
	_check(plate.modulate.v < 0.5 and Sg.plate_material().albedo_color.g < Sg.PLATE.g * 0.5, "unshaded street sign plates dim at night")
	dn.apply(0.0)
	_check(SL.lit == 0.0 and TC.lit == 0.0 and not env.glow_enabled and not car.light_mesh.visible, "by day they are all off again")
	_check(plate.modulate == Color.WHITE and Sg.plate_material().albedo_color == Sg.PLATE, "and the sign plates are back to full colour")
	dn.free()
	sun.free()
	plate.free()
	car.free()
	lamps.free()
	who.free()
	_finished.append("street_lights")
