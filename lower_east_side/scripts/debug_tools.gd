extends Node
## Debug-only hooks, driven by command-line switches after `--`:
##   --autotest           play through the loop headless and exit 1 on any failure
##   --continue-check     buy the bodega, save, restart the scene from the save and
##                        check the bodega comes back in the same place (exit 1 if not)
##   --pose=edge|traffic|cards|dice   stand somewhere useful for a screenshot
##   --screenshot=out.png save a frame and quit
##   SIGNPROBE=<n> (env)  stand in front of shop sign n
## main.gd adds this node only when read_switches() finds something, and
## read_switches() finds nothing in release builds, so exported games ignore them.

const SaveGame := preload("res://scripts/save_game.gd")
const CONTINUE_SAVE := "user://_continue_check.json"

## What the first --continue-check pass saved. A static var outlives the scene
## reload, so the second pass can compare against it.
static var _continue_expect := {}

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
	if switches.has("--continue-check"):
		_continue_check()
	if switches.get("--pose") == "dice" and placed.has("dice"):
		GameState.add_cash(180)
		var dts: Vector2 = placed.dice.get_meta("to_street")
		var dp: Vector3 = placed.dice.global_position
		var dalong := Vector3(-dts.y, 0, dts.x)
		player.global_position = dp + Vector3(dts.x, 0, dts.y) * 1.6 + dalong * 0.9 + Vector3(0, 0.5, 0)
		var dlook := dp - player.global_position
		player.face_yaw(atan2(-dlook.x, -dlook.z) - 0.35)
		await get_tree().create_timer(0.3).timeout
		placed.dice.roller.forced = [[6, 2]]
		placed.dice.use(player)
		await placed.dice.roll()
		await get_tree().create_timer(0.3).timeout
		if switches.has("--screenshot"):
			get_viewport().get_texture().get_image().save_png(switches["--screenshot"])
			get_tree().quit()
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

func _autotest_dice(p, log: Callable) -> void:
	var dice = _placed.get("dice")
	if dice == null:
		return
	_calm_down()
	GameState.add_cash(maxi(200 - GameState.cash, 0))
	dice.tumble_secs = 0.1
	p.global_position = dice.global_position + Vector3(0, 0.5, 0)
	await get_tree().create_timer(0.3).timeout
	log.call("dice prompt: " + dice.prompt(p))
	# Come-out 7 on a $50 stake: an even-money win.
	dice.roller.forced = [[3, 4]]
	var cash0 := GameState.cash
	var heat0 := GameState.heat
	dice.use(p)
	_check(dice.state() == "bet" and p.frozen, "shooting dice opens the stake picker and holds the player")
	dice.choose_stake(1)
	_check(dice.stake() == 50, "the stake picker moves to $50")
	await dice.roll()
	log.call("dice come-out 7")
	_check(GameState.cash == cash0 + 50 and not p.frozen, "a come-out 7 pays the stake and frees the player")
	_check(GameState.heat > heat0, "a dice round raises heat")
	_check(not dice.can_start(), "the dice game has a cooldown after a round")
	await get_tree().create_timer(dice.COOLDOWN + 0.2).timeout
	_calm_down()
	# Point 6, then a 9, then seven out: lose the stake.
	dice.roller.forced = [[2, 4], [4, 5], [6, 1]]
	var cash1 := GameState.cash
	dice.use(p)
	await dice.roll()
	_check(dice.state() == "point", "a come-out 6 sets the point")
	await dice.roll()
	_check(dice.state() == "point" and GameState.cash == cash1, "a 9 with the point on 6 rolls again")
	await dice.roll()
	log.call("dice point 6, seven out")
	_check(GameState.cash == cash1 - dice.stake() and dice.state() == "off" and not p.frozen, "seven out loses the stake and frees the player")
	_calm_down()

## main.gd calls this when the map can't be loaded or downloaded: the autotest and
## the continue check fail straight away, with the reason, rather than hang.
func map_failed(why: String) -> void:
	if not (switches.has("--autotest") or switches.has("--continue-check")):
		return
	_check(false, "the map loads (%s)" % why)
	if switches.has("--continue-check"):
		_finish_continue_check()
	else:
		_finish_autotest()

# ---------------------------------------------------------------- continue check

## Called by main.gd before it reads the save: point it at a scratch file, and
## start the first pass from a new run.
static func begin_continue_check() -> void:
	SaveGame.path = CONTINUE_SAVE
	if _continue_expect.is_empty():
		SaveGame.erase()

func _continue_check() -> void:
	var biz = _placed.get("bodega")
	_check(biz != null, "the bodega was placed")
	if biz == null:
		_finish_continue_check()
		return
	if _continue_expect.is_empty():
		# First pass: buy the bodega, put something in the register, save, restart.
		GameState.add_cash(biz.price + 123)
		biz.use(player)
		biz.register = 75
		var lm = _placed.get("laundromat")
		if lm:
			GameState.add_cash(lm.price)
			lm.restore(true, 0)
			GameState.add_business(lm.business_name)
			lm.register = 210
		player.carry("phone")
		GameState.add_heat(20.0)  # below Wanted, so no cops come for the restored run
		get_parent().save_run()
		_continue_expect = {"pos": biz.global_position, "register": 75, "cash": GameState.cash, "heat": GameState.heat}
		print("CONTINUE saved bodega at %s, cash %d" % [biz.global_position, GameState.cash])
		_check(biz.owned and FileAccess.file_exists(SaveGame.path), "the run with an owned bodega was saved")
		if not _failures.is_empty():
			_finish_continue_check()
			return
		get_tree().reload_current_scene.call_deferred()
		return
	# Second pass: the scene was rebuilt from the save.
	var want: Dictionary = _continue_expect
	print("CONTINUE restored bodega at %s, cash %d" % [biz.global_position, GameState.cash])
	_check(biz.global_position.is_equal_approx(want.pos), "the bodega is back where it was (%s, saved %s)" % [biz.global_position, want.pos])
	_check(biz.owned and GameState.owned.has(biz.business_name), "the bodega is still owned")
	_check(biz.register == want.register, "the register is restored (%d, saved %d)" % [biz.register, want.register])
	var lm2 = _placed.get("laundromat")
	_check(lm2 != null and lm2.owned and lm2.register == 210 and GameState.owned.has("LAUNDROMAT"),
		"the laundromat is still owned with its register")
	_check(GameState.cash == want.cash, "the cash is restored (%d, saved %d)" % [GameState.cash, want.cash])
	_check(player.carrying == "phone", "the carried goods are restored (%s)" % player.carrying)
	_check(GameState.heat > 0.0 and GameState.heat <= want.heat, "the heat is restored (%.1f, saved %.1f)" % [GameState.heat, want.heat])
	_finish_continue_check()

func _finish_continue_check() -> void:
	SaveGame.erase()
	_continue_expect = {}
	print("CONTINUE_CHECK %s: %d failure(s)" % ["FAILED" if _failures.size() > 0 else "PASSED", _failures.size()])
	get_tree().quit(1 if _failures.size() > 0 else 0)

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
	for key in ["bodega", "laundromat", "cards", "dice", "fence"]:
		_check(_placed.has(key), "%s was placed" % key)
		if not _placed.has(key):
			_finish_autotest()
			return
		var n: Node3D = _placed[key]
		var xz := Vector2(n.global_position.x, n.global_position.z)
		log.call("placement %s open=%s free_dirs_1m=%d on_road=%s" % [key, _places.is_open(xz), _places.clearance(xz, 1.0), _places.on_road(xz, 0.0)])
		_check(_places.is_open(xz) and not _places.on_road(xz, 0.0), "%s sits on open sidewalk" % key)
	_check(_placed.cars.size() >= 3, "at least 3 parked cars (got %d)" % _placed.cars.size())
	await get_tree().process_frame  # process_frame fires before _process, so wait two
	await get_tree().process_frame
	var start_wp := get_tree().get_first_node_in_group("waypoint")
	_check(start_wp != null and start_wp.target == "car", "a fresh run's waypoint points to a car to break into")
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
		var wp := get_tree().get_first_node_in_group("waypoint")
		_check(wp != null and wp.target == "fence", "the waypoint points to the fence while carrying goods")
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
	await _autotest_dice(p, log)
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
	var laundromat = _placed.get("laundromat")
	if laundromat:
		GameState.add_cash(maxi(laundromat.price - GameState.cash, 0))
		await get_tree().create_timer(0.1).timeout
		var lwp := get_tree().get_first_node_in_group("waypoint")
		_check(lwp != null and lwp.target == "laundromat", "with the bodega owned, the waypoint points to the laundromat")
		p.global_position = laundromat.global_position + Vector3(0, 0.5, 0)
		await get_tree().create_timer(0.3).timeout
		log.call("laundromat prompt: " + laundromat.prompt(p))
		var cash_l := GameState.cash
		laundromat.use(p)
		_check(laundromat.owned and GameState.cash == cash_l - laundromat.price and GameState.owned.has("LAUNDROMAT"),
			"buying the laundromat costs its price")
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
	# #14: the results screen follows the goal banner and pauses the game.
	var results := get_tree().get_first_node_in_group("results")
	await get_tree().create_timer(results.DELAY + 0.5).timeout
	_check(results.visible and get_tree().paused, "the results screen opens after the goal and pauses the game")
	results.close()
	_check(not get_tree().paused, "keep playing resumes the game")
	_finish_autotest()
