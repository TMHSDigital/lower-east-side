extends Node
## Debug-only hooks, driven by command-line switches after `--`:
##   --autotest           play through the loop headless and exit 1 on any failure
##   --pose=edge|traffic|cards   stand somewhere useful for a screenshot
##   --screenshot=out.png save a frame and quit
##   SIGNPROBE=<n> (env)  stand in front of shop sign n
## main.gd adds this node only when read_switches() finds something, and
## read_switches() finds nothing in release builds, so exported games ignore them.

var switches := {}
var player: CharacterBody3D
var hud  # hud.gd

var _placed := {}
var _places  # placement.gd
var _failures: Array[String] = []
var _shot_frames := 0

static func read_switches() -> Dictionary:
	var out := {}
	if not OS.is_debug_build():
		return out
	for a in OS.get_cmdline_user_args():
		out[a.get_slice("=", 0)] = a.get_slice("=", 1) if "=" in a else true
	if OS.has_environment("SIGNPROBE"):
		out["SIGNPROBE"] = OS.get_environment("SIGNPROBE")
	return out

func _ready() -> void:
	set_process(switches.has("--screenshot"))

func _process(_delta: float) -> void:
	# `godot --path . -- --screenshot=out.png` saves a frame and quits.
	_shot_frames += 1
	if _shot_frames == 160:
		get_viewport().get_texture().get_image().save_png(switches["--screenshot"])
		get_tree().quit()

func probe_sign(holder: Node3D) -> void:
	# SIGNPROBE: stand back from one shop sign, facing it.
	if not switches.has("SIGNPROBE") or holder.get_child_count() == 0:
		return
	var lab: Label3D = holder.get_child(int(switches["SIGNPROBE"]) % holder.get_child_count())
	var nn := lab.global_transform.basis.z
	player.global_position = lab.global_position + nn * 9.0 + Vector3(0, -2.5, 0)
	player.face_yaw(atan2(nn.x, nn.z))

func after_spawn(placed: Dictionary, street_samples: Array, bmax: Vector2, places) -> void:
	# Runs once the gameplay objects and traffic are in place.
	_placed = placed
	_places = places
	if switches.get("--pose") == "edge":
		# Debug view: from the street sample nearest the east map edge, look outward.
		var best = street_samples[0]
		for ss in street_samples:
			if ss.p.x > best.p.x and ss.p.x < bmax.x - 25.0:
				best = ss
		player.global_position = Vector3(best.p.x, 0.6, best.p.y)
		player.face_yaw(-PI / 2)
	if switches.get("--pose") == "traffic":
		# Debug view: stand on the sidewalk beside a moving car, camera on it.
		var cars_t := get_tree().get_nodes_in_group("traffic")
		if not cars_t.is_empty():
			var tc: Node3D = cars_t[0]
			var hw: float = tc.half_width
			var e: Array = tc.seg_ends()
			var fwd: Vector2 = (e[1] - e[0]).normalized()
			var right := Vector2(-fwd.y, fwd.x)
			for held in cars_t:
				held.set_physics_process(false)  # hold still for the screenshot
			var pp: Vector2 = e[0] + fwd * (tc.distance_along() + 9.0) + right * (hw + 1.2)
			player.global_position = Vector3(pp.x, 0.6, pp.y)
			var look := tc.global_position - player.global_position
			player.face_yaw(atan2(-look.x, -look.z) + 0.25)
	if switches.has("--autotest"):
		_autotest()
	if switches.get("--pose") == "cards" and placed.has("cards"):
		GameState.add_cash(410)
		GameState.add_heat(30)
		var ts: Vector2 = placed.cards.get_meta("to_street")
		var tp: Vector3 = placed.cards.global_position
		var along := Vector3(-ts.y, 0, ts.x)
		player.global_position = tp + Vector3(ts.x, 0, ts.y) * 1.2 + along * 1.6 + Vector3(0, 0.5, 0)
		# Camera behind the player, turned so the table sits left of the player on screen.
		var look := tp - player.global_position
		player.face_yaw(atan2(-look.x, -look.z) - 0.55)
		await get_tree().create_timer(0.3).timeout
		placed.cards.use(player)
		await get_tree().create_timer(0.8).timeout
		if switches.has("--screenshot"):
			get_viewport().get_texture().get_image().save_png(switches["--screenshot"])
			get_tree().quit()

# ---------------------------------------------------------------- autotest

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
	if not switches.has("--screenshot"):
		get_tree().quit(1 if _failures.size() > 0 else 0)

func _autotest() -> void:
	var p := player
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
		log.call("placement %s open=%s free_dirs_1m=%d on_road=%s" % [key, _places.is_open(xz), _places.clearance(xz, 1.0), _places.on_road(xz, 0.0)])
		_check(_places.is_open(xz) and not _places.on_road(xz, 0.0), "%s sits on open sidewalk" % key)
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
	hud.set_needle_time(0.0)
	hud.resolve_timing()
	log.call("card game (timing at start, should miss)")
	_check(GameState.cash == cash_cards and not p.frozen, "a missed card game pays nothing and frees the player")
	await get_tree().create_timer(3.2).timeout
	GameState.heat = 0.0
	cash_cards = GameState.cash
	_placed.cards.use(p)
	hud.force_needle_to_perfect()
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
