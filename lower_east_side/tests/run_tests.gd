extends SceneTree
## Headless unit tests for the game rules. Run from the repo root:
##   godot --headless --path lower_east_side --script res://tests/run_tests.gd
## Exits 1 if any check fails.

const GameStateScript := preload("res://scripts/game_state.gd")
const MapData := preload("res://scripts/map_data.gd")

const GROUPS := ["cash", "goal", "bust", "heat", "map_data", "card_timing", "road_grid", "glitches", "gamepad", "cop_spot"]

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
	var main: Node3D = load("res://scripts/main.gd").new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 12345
	for i in 300:
		var a := Vector2(rng.randf_range(-200, 200), rng.randf_range(-200, 200))
		var b := a + Vector2.RIGHT.rotated(rng.randf() * TAU) * rng.randf_range(0.5, 60.0)
		main.road_segs.append([a, b, rng.randf_range(1.0, 8.0)])
	main._build_road_grid()
	var mismatches := 0
	for i in 3000:
		var p := Vector2(rng.randf_range(-230, 230), rng.randf_range(-230, 230))
		var m: float = [0.0, 0.4, 0.5, 0.6, 2.0, 3.0][i % 6]
		var brute := false
		for r in main.road_segs:
			if Geometry2D.get_closest_point_to_segment(p, r[0], r[1]).distance_to(p) < r[2] + m:
				brute = true
				break
		if main._on_road(p, m) != brute:
			mismatches += 1
	_check(mismatches == 0, "_on_road with the grid matches a full scan (%d mismatches)" % mismatches)
	var rects: Array[Rect2] = []
	for i in 300:
		rects.append(Rect2(Vector2(rng.randf_range(-230, 230), rng.randf_range(-230, 230)), Vector2(rng.randf_range(2, 40), rng.randf_range(2, 40))))
	var with_grid := rects.map(func(r): return main._street_crosses(r))
	main._road_grid.clear()  # no grid: _street_crosses scans every segment
	var full_scan := rects.map(func(r): return main._street_crosses(r))
	_check(with_grid == full_scan, "_street_crosses with the grid matches a full scan")
	main.free()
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
	sub.source_code = "extends \"res://scripts/main.gd\"\n" \
		+ "var open_points := []\n" \
		+ "var seen_points := []\n" \
		+ "func _is_open(p: Vector2) -> bool:\n\treturn p in open_points\n" \
		+ "func _can_see(p: Vector2, to: Vector3) -> bool:\n\treturn p in seen_points\n"
	sub.reload()
	var main: Node3D = sub.new()
	var near := Vector2(5, 0)
	var a := Vector2(20, 0)
	var b := Vector2(30, 0)
	var far := Vector2(80, 0)
	main.street_samples = [{"p": near}, {"p": a}, {"p": b}, {"p": far}]
	main.open_points = [near, a, b, far]
	main.seen_points = [b]
	_check(main._cop_spot_in(Vector2.ZERO, Vector3.ZERO, main.street_samples) == b,
		"a visible sample in the ring is chosen")
	main.seen_points = []
	var spot = main._cop_spot_in(Vector2.ZERO, Vector3.ZERO, main.street_samples)
	_check(spot == a or spot == b, "without line of sight, any sample in the ring is chosen")
	main.street_samples = [{"p": near}, {"p": far}]
	_check(main._cop_spot_in(Vector2.ZERO, Vector3.ZERO, main.street_samples) == far,
		"with an empty ring the nearest open sample beyond 18 m is used")
	main.open_points = [near]
	main.street_samples = [{"p": near}, {"p": a}]
	_check(main._cop_spot_in(Vector2.ZERO, Vector3.ZERO, main.street_samples) == null,
		"no open sample beyond 18 m means no spawn")
	main.free()
	_finished.append("cop_spot")
