extends SceneTree
## Headless unit tests for the game rules. Run from the repo root:
##   godot --headless --path lower_east_side --script res://tests/run_tests.gd
## Exits 1 if any check fails.

const GameStateScript := preload("res://scripts/game_state.gd")
const MapData := preload("res://scripts/map_data.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const Settings := preload("res://scripts/settings.gd")
const SaveGame := preload("res://scripts/save_game.gd")
const DiceRules := preload("res://scripts/dice_rules.gd")

const GROUPS := ["cash", "goal", "bust", "heat", "map_data", "card_timing", "road_grid", "glitches", "gamepad", "cop_spot", "settings", "pause", "save", "waypoint", "results", "card_assist", "controls", "ui_scale", "hud_fit", "info", "city_builder", "traffic", "map_failed", "dice_rules"]

var _failed := 0
var _passed := 0
var _finished: Array[String] = []

func _initialize() -> void:
	# Runs once the autoloads exist (hud.gd refers to the GameState autoload).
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
	_test_dice_rules()
	# A script error aborts a test function without failing a check; catch that here.
	for g in GROUPS:
		_check(g in _finished, "test group '%s' ran to the end" % g)
	print("TESTS %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed > 0 else 0)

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
	gs.goal_reached.connect(func(): fired[0] += 1)
	gs.add_cash(gs.GOAL_CASH)
	_check(fired[0] == 0, "goal needs a business as well as cash")
	gs.owned["BODEGA"] = true
	gs.add_cash(1)
	gs.add_cash(1)
	_check(fired[0] == 1 and gs.goal_done, "goal fires once when cash and a business are both there")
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
	var levels := {24.9: 0, 25.0: 1, 49.9: 1, 50.0: 2, 74.9: 2, 75.0: 3, 100.0: 3}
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
	_check(gs.heat == 100.0, "heat is capped at 100")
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
	_finished.append("map_data")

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
	gs.add_business("BODEGA")
	_check(gs.goal_done, "buying a business with $%d left reaches the goal" % gs.GOAL_CASH)
	# #10: a bust is visible for a moment, so a cancelled card game skips its penalty.
	_check(not gs.just_busted(), "no bust yet")
	gs.bust()
	_check(gs.just_busted(), "just_busted() is true right after a bust")
	gs._process(gs.BUST_GRACE + 0.1)
	_check(not gs.just_busted(), "just_busted() clears after the grace period")
	gs.free()
	# #10: a looted car gets its exact colour back when it respawns.
	var fake := GDScript.new()
	fake.source_code = "extends Node3D\nvar carrying := \"\"\nfunc carry(item): carrying = item\n"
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
	gs.owned["BODEGA"] = true
	gs.elapsed = 321.5
	gs.run_seed = 98765
	var data: Dictionary = gs.to_save()
	data["bodega"] = {"owned": true, "register": 150}
	_check(SaveGame.write(data), "the run is written")
	gs.free()
	var back := SaveGame.read()
	var gs2 := _state()
	gs2.load_save(back)
	_check(gs2.cash == 1234 and gs2.owned.has("BODEGA") and gs2.run_seed == 98765 and gs2.elapsed == 321.5,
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
	_check(cooled.heat == 100.0, "saved heat is clamped to 100")
	cooled.load_save({"heat": "hot"})
	_check(cooled.heat == 0.0, "a bad heat value loads as calm")
	cooled.free()
	var MainScript = load("res://scripts/main.gd")
	_check(MainScript.saved_item({"carrying": "laptop bag"}) == "laptop bag", "the carried item comes back")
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
	_check(gs2.cash == 0 and gs2.owned.is_empty() and gs2.elapsed == 0.0 and not gs2.goal_done,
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
	_check(Waypoint.choose("phone", 0, false, 600, 0) == "fence", "carrying goods points to the fence")
	_check(Waypoint.choose("phone", 5000, true, 600, 400) == "fence", "goods come first, even with a full register")
	_check(Waypoint.choose("", 100, false, 600, 0) == "", "no goods and no money: no waypoint")
	_check(Waypoint.choose("", 600, false, 600, 0) == "bodega", "enough cash points to the bodega for sale")
	_check(Waypoint.choose("", 5000, true, 600, 50) == "", "a nearly empty register is not worth a trip")
	_check(Waypoint.choose("", 0, true, 600, Waypoint.COLLECT_AT) == "bodega", "a register worth collecting points to the bodega")
	# #38: with nothing else to do, the arrow points to a car to break into.
	_check(Waypoint.choose("", 0, false, 600, 0, true) == "car", "a fresh run points to a car")
	_check(Waypoint.choose("", 0, false, 600, 0, false) == "", "no car to break into: no waypoint")
	_check(Waypoint.choose("phone", 0, false, 600, 0, true) == "fence", "goods still point to the fence")
	_check(Waypoint.choose("", 600, false, 600, 0, true) == "bodega", "a bodega you can buy still comes first")
	_check(Waypoint.choose("", 5000, true, 600, 0, true) == "", "with the bodega's price in hand, cars aren't worth pointing to")
	# #36: the laundromat is next once the bodega is yours.
	var laundry := {"owned": false, "price": 1500, "register": 0}
	_check(Waypoint.choose("", 1500, true, 600, 0, true, laundry) == "laundromat", "with the bodega owned and the cash in hand, point to the laundromat")
	_check(Waypoint.choose("", 1500, false, 600, 0, true, laundry) == "bodega", "the bodega is bought first")
	_check(Waypoint.choose("", 1000, true, 600, 0, false, laundry) == "", "not enough for the laundromat: no waypoint")
	_check(Waypoint.choose("", 0, true, 600, 0, false, {"owned": true, "price": 1500, "register": Waypoint.COLLECT_AT}) == "laundromat",
		"a laundromat register worth collecting points to it")
	_check(Waypoint.choose("", 0, true, 600, Waypoint.COLLECT_AT, false, {"owned": true, "price": 1500, "register": 500}) == "bodega",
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
	# #29: the goal, controls and credits fade from the HUD, and the pause menu keeps them.
	var hud: CanvasLayer = load("res://scripts/hud.gd").new()
	root.add_child(hud)
	hud.info_secs = 0.1
	hud.set_info("Goal line\n{controls}\nMap data (c) OpenStreetMap contributors.")
	_check(hud.info_label.modulate.a == 1.0 and "OpenStreetMap" in hud.info_label.text, "the info block shows at the start")
	await create_timer(2.0).timeout
	_check(hud.info_label.modulate.a == 0.0, "the info block fades after its time")
	var menu: CanvasLayer = load("res://scripts/pause_menu.gd").new()
	root.add_child(menu)
	await process_frame
	menu.open()
	_check(menu.about.visible and "OpenStreetMap" in menu.about.text and "Goal line" in menu.about.text, "the pause menu shows the goal, controls and credits")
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
	_check("Start pause" in hud.info_label.text, "the HUD hints follow too, though the HUD is paused")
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
		geom.append({"lat": cb._lat0 - p.y / cb.M_PER_LAT, "lon": cb._lon0 + p.x / cb._m_per_lon})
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
	_check(city.get_node_or_null("Buildings") != null and city.get_node_or_null("Roads") != null, "building and street meshes are added")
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
	car.bounds = Rect2(-10, -20, 110, 40)  # the city ends at x = 100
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
	car.bounds = Rect2()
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

func _test_dice_rules() -> void:
	var R := DiceRules
	for t in [7, 11]:
		_check(R.resolve(0, t).result == R.WIN, "come-out %d wins" % t)
	for t in [2, 3, 12]:
		_check(R.resolve(0, t).result == R.LOSE, "come-out %d loses" % t)
	for t in [4, 5, 6, 8, 9, 10]:
		var r := R.resolve(0, t)
		_check(r.result == R.POINT and r.point == t, "come-out %d sets the point" % t)
	_check(R.resolve(6, 6).result == R.WIN and R.resolve(6, 6).point == 0, "making the point wins and ends the round")
	_check(R.resolve(6, 7).result == R.LOSE, "a 7 after the point loses")
	for t in [2, 3, 11, 12, 9]:
		var r := R.resolve(6, t)
		_check(r.result == R.AGAIN and r.point == 6, "%d with the point on 6 rolls again" % t)
	for s in R.STAKES:
		_check(R.payout(s, R.WIN) == s and R.payout(s, R.LOSE) == -s, "a $%d stake pays even money" % s)
	_check(R.payout(50, R.POINT) == 0, "setting a point moves no money")
	_check(R.affordable(10).is_empty() and R.affordable(60) == [25, 50] and R.affordable(500) == [25, 50, 100],
		"only stakes the player can cover are offered")
	var roller := R.Roller.new()
	roller.forced = [[1, 2], [6, 6]]
	_check(roller.roll() == [1, 2] and roller.roll() == [6, 6], "forced rolls come out in order")
	var free := roller.roll()
	_check(free.size() == 2 and free[0] >= 1 and free[0] <= 6 and free[1] >= 1 and free[1] <= 6, "a free roll is two dice from 1 to 6")
	_check(R.describe(0, 7, R.resolve(0, 7)) == "Winner, 7" and R.describe(6, 7, R.resolve(6, 7)) == "Seven out",
		"the HUD line names the result")
	_finished.append("dice_rules")
