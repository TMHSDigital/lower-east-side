extends RefCounted
## --continue-check: buy the businesses, save, restart the scene from the save and check
## the run comes back the same. Two passes of one function, told apart by `expect`; then a
## third starts from a real M1 save (tests/fixtures) and checks it is converted.

const SaveGame := preload("res://scripts/save_game.gd")
const MapData := preload("res://scripts/map_data.gd")
const CONTINUE_SAVE := "user://_continue_check.json"

## The M1 save's scratch copy: in a folder of its own, because converting it leaves a
## backup beside it, and one beside save.json would be the player's.
const M1_SAVE := "user://_continue_check_m1/save.json"
const M1_FIXTURE := "res://tests/fixtures/save_v2_m1.json"
static var from_m1 := false  # the third pass is on

## What the first pass saved. A static var outlives the scene reload, so the second
## pass can compare against it.
static var expect := {}

## Called by main.gd (through DebugTools) before it reads the save: point it at a
## scratch file, and start the first pass from a new run.
static func begin() -> void:
	SaveGame.path = M1_SAVE if from_m1 else CONTINUE_SAVE
	if expect.is_empty():
		SaveGame.erase()

## Where every placed thing stands, rounded to centimetres, for comparing two launches.
static func place_positions(placed: Dictionary) -> Dictionary:
	var out := {}
	for key in placed:
		var v = placed[key]
		if v is Node3D:
			out[key] = Vector3(v.global_position).snapped(Vector3.ONE * 0.01)
		elif v is Array and key == "cars":
			out[key] = v.map(func(c): return Vector3(c.global_position).snapped(Vector3.ONE * 0.01))
	return out

func run(dt: Node) -> void:
	var biz = dt._placed.get("bodega")
	dt._check(biz != null, "the bodega was placed")
	if biz == null:
		dt._finish_continue_check()
		return
	if expect.is_empty():
		_first_pass(dt, biz)
		return
	if from_m1:
		await _m1_pass(dt)
		return
	await _second_pass(dt, biz)

## First pass: buy the bodega, put something in the register, save, restart.
func _first_pass(dt: Node, biz) -> void:
	var player: CharacterBody3D = dt.player
	var placed: Dictionary = dt._placed
	GameState.add_cash(biz.price + 123)
	biz.use(player)
	GameState.add_cash(biz.upgrade_cost())
	dt._check(biz.upgrade() and biz.level == 2, "the bodega is upgraded to level 2 before saving")
	biz.register = 75
	var lm = placed.get("laundromat")
	if lm:
		GameState.add_cash(lm.price)
		lm.restore(true, 0)
		GameState.add_business(lm.id)
		lm.register = 210
	var pz = placed.get("pizzeria")
	if pz:
		pz.restore(true, 0)
		GameState.add_business(pz.id)
		pz.register = 480
	GameState.bills["pizzeria"] = {"owed": 33, "day": 0}  # upkeep left over from a bad day
	player.carry("phone")  # what older saves call the pager
	GameState.rep = 340  # level 2, 340/700: both survive the restart
	GameState.rep_changed.emit(GameState.rep)
	GameState.stash = 340  # banked money survives the restart too
	player.health.hp = 40.0  # and so does being hurt (#133)
	GameState.thanked = {"day": 0, "for": ["hydrant"]}
	player.inventory.give("bat")
	player.inventory.give("handgun")
	GameState.look = GameState.Look.clean({"base": "f", "height": 1.62, "skin": 4, "hair": "bob01", "wear": {"all": ["overalls", ""], "shoe": ["black", ""]}})
	GameState.closet = GameState.Look.clean_closet({"top_tee": ["7a2f2b"]}, GameState.look)
	GameState.look_offered = true
	player.inventory.add_ammo("handgun", 20)
	# Review Focus 1 and 5: a job with people out (Dot's beat-down, its man in crew turf)
	# is on when the run is saved; loading drops it, with nobody it brought left over.
	var dot = placed.get("dot")
	if dot:
		dot.use(player)  # talk...
		dot.use(player)  # ...and take the beat-down: on when saved, dropped when loaded
	var job_people := dt.get_tree().get_nodes_in_group("job_spawn").size()
	dt._check(GameState.job.get("id") == "beat_down" and job_people == 1, "the beat-down is on, its man out on the street (%d)" % job_people)
	var spots: Array = placed.get("tags", [])
	var tag_at = null
	if not spots.is_empty():
		spots[0].finish()  # a tag on a gate
		tag_at = spots[0].spot_xz()
	var cars: Array = placed.get("cars", [])
	if not cars.is_empty():
		cars[0].restore_looted(50.0)  # a car broken into a moment ago
	# Turf: the bodega counts toward its zone, and a job's worth there takes it (a
	# business and work take a zone nobody holds); a crew zone part taken and the crew
	# provoked must come back too.
	var turf = dt.get_parent().turf
	var biz_zone: String = turf.zone_at(Vector2(biz.global_position.x, biz.global_position.z))
	dt._check(turf.control(biz_zone) >= 50.0, "owning the bodega counts toward its zone (%.0f)" % turf.control(biz_zone))
	if turf.owner_of(biz_zone) != "player":
		turf.credit(biz_zone, &"job")
	var crew_zone: String = turf.crew_zone_ids()[0] if not turf.crew_zone_ids().is_empty() else ""
	if crew_zone != "":
		turf.add_control(crew_zone, 30.0, &"test")
	GameState.crews = {"vesper": {"hostile": true}}
	var start_at := player.global_position
	_step_aside(dt)
	# Review Focus 1: saved at the wheel of a stolen car, the run comes back on foot
	# beside where the car was (the car isn't saved). cars[1] stays ready to break into.
	var drove = cars[1] if cars.size() > 1 else null
	var car_at := Vector3.INF
	if drove != null:
		dt._check(player.enter_car(drove), "the player gets into a parked car before saving")
		car_at = player.global_position
	GameState.heat = 0.0  # the tag's and the car's heat go; the 20 below stays under Wanted
	GameState.add_heat(20.0)  # below Wanted, so no cops come for the restored run
	GameState.check_milestones()  # the zone was taken just now, before GameState's next check
	dt.get_parent().save_run()
	var stood_at := Vector3(GameState.pos[0], GameState.pos[1], GameState.pos[2])
	if drove != null:
		dt._check(player.in_vehicle() and Vector2(stood_at.x, stood_at.z).distance_to(Vector2(car_at.x, car_at.z)) < 25.0
			and dt.get_parent().can_stand_at(Vector2(stood_at.x, stood_at.z)),
			"saved at the wheel: the save holds a spot to stand beside the car (%s, car at %s)" % [stood_at, car_at])
	# Task 27: the milestones reached so far (the bodega bought, the zone taken) are saved.
	dt._check(GameState.reached("first_business") and GameState.reached("first_block"),
		"the first pass has reached first_business and first_block (%s)" % [GameState.milestones])
	expect = {"look": GameState.look.duplicate(true), "closet": GameState.closet.duplicate(true), "bills": GameState.bills.duplicate(true), "milestones": GameState.milestones.duplicate(), "stash": GameState.stash, "rep": GameState.rep, "pos": biz.global_position, "places": place_positions(placed), "register": 75, "cash": GameState.cash, "heat": GameState.heat,
		"job": GameState.job.get("id", ""), "job_people": job_people, "tag": tag_at, "biz_zone": biz_zone, "crew_zone": crew_zone,
		"turf": GameState.turf.duplicate(true), "spots": spots.size(), "cars": cars.size(), "stood": stood_at, "start": start_at}
	print("CONTINUE saved bodega at %s, cash %d" % [biz.global_position, GameState.cash])
	dt._check(biz.owned and FileAccess.file_exists(SaveGame.path), "the run with an owned bodega was saved")
	if not dt._failures.is_empty():
		dt._finish_continue_check()
		return
	# A cold start: GameState goes back to its launch defaults before the reload, so the
	# second pass sees only what came back from the save file, as a fresh launch would.
	# Deferred, so a save already queued this frame (a milestone's) still writes the run.
	(func() -> void:
		_forget_run()
		dt.get_tree().reload_current_scene()).call_deferred()

## Puts GameState back to what a fresh launch holds, before main.gd reads the save.
static func _forget_run() -> void:
	GameState.reset()
	GameState.queued_toast = ""
	GameState.heat_scale = 1.0

## Moves the player a few metres to open ground off the road, so the save holds a
## position that is not the start place. Returns where they stand.
func _step_aside(dt: Node) -> Vector3:
	var player: CharacterBody3D = dt.player
	var main = dt.get_parent()
	var from := Vector2(player.global_position.x, player.global_position.z)
	for i in 16:
		var at := from + Vector2.RIGHT.rotated(i * TAU / 16.0) * 4.0
		if main.can_stand_at(at):
			player.global_position = Vector3(at.x, player.global_position.y, at.y)
			break
	return player.global_position

## Second pass: the scene was rebuilt from the save.
func _second_pass(dt: Node, biz) -> void:
	var player: CharacterBody3D = dt.player
	var placed: Dictionary = dt._placed
	var want: Dictionary = expect
	print("CONTINUE restored bodega at %s, cash %d" % [biz.global_position, GameState.cash])
	dt._check(biz.global_position.is_equal_approx(want.pos), "the bodega is back where it was (%s, saved %s)" % [biz.global_position, want.pos])
	var now_places := place_positions(placed)
	dt._check(now_places == want.places, "every place is where it was before the restart (%s, saved %s)" % [now_places, want.places])
	dt._check(biz.owned and GameState.owned.has(biz.id), "the bodega is still owned")
	dt._check(GameState.look == want.look and GameState.closet == want.closet and GameState.look_offered and player._look == want.look,
		"the player looks and owns what they did (%s)" % [GameState.look])
	dt._check(biz.register == want.register, "the register is restored (%d, saved %d)" % [biz.register, want.register])
	dt._check(biz.level == 2 and GameState.business_levels.get("bodega") == 2 and biz.register_cap == roundi(biz.base_cap * 1.5)
		and biz.income == roundi(biz.base_income * 1.25),
		"the bodega's level 2 survives the restart, with its cap and income (level %d, cap $%d)" % [biz.level, biz.register_cap])
	var lm2 = placed.get("laundromat")
	dt._check(lm2 != null and lm2.owned and lm2.register == 210 and GameState.owned.has("laundromat"),
		"the laundromat is still owned with its register")
	var pz2 = placed.get("pizzeria")
	dt._check(pz2 != null and pz2.owned and pz2.register == 480 and GameState.owned.has("pizzeria"),
		"the pizzeria is still owned with its register")
	dt._check(GameState.bills == want.bills and pz2 != null and pz2.upkeep_owed() == 33 and want.bills.size() == 3,
		"the bills come back, with the upkeep still owed (%s, saved %s)" % [GameState.bills, want.bills])
	dt._check(player.health.hp >= 40.0 and player.health.hp < 75.0, "the player is as hurt as before (health %.0f, saved 40)" % player.health.hp)
	dt._check(GameState.thanked == {"day": 0, "for": ["hydrant"]}, "the block has thanked them for the hydrant already (%s)" % [GameState.thanked])
	dt._check(GameState.stash == want.stash and want.stash > 0, "the stash is restored (%d, saved %d)" % [GameState.stash, want.stash])
	dt._check(player.inventory.melee == "bat" and player.inventory.gun == "handgun" and player.inventory.ammo.get("handgun", 0) == 32,
		"the bat and the handgun with 32 rounds are restored (%s)" % [player.inventory.to_save()])
	dt._check(GameState.rep == want.rep and want.rep >= 340 and GameState.rep_level() == 2, "the rep is restored (%d, saved %d, level %d)" % [GameState.rep, want.rep, GameState.rep_level()])
	var hud = dt.get_tree().get_first_node_in_group("hud")
	dt._check(hud != null and hud.rep_label.text == GameState.RepCatalog.readout(want.rep), "the HUD rep readout shows the restored rep (%s)" % (hud.rep_label.text if hud else "no hud"))
	dt._check(GameState.cash == want.cash, "the cash is restored (%d, saved %d)" % [GameState.cash, want.cash])
	dt._check(Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(want.stood.x, want.stood.z)) < 1.0
		and want.stood.distance_to(want.start) > 1.0,
		"the player is back where the save put them (%s, saved %s)" % [player.global_position, want.stood])
	dt._check(dt.get_parent()._tiles.live_at(Vector2(player.global_position.x, player.global_position.z)), "with the city there up in full")
	dt._check(not player.in_vehicle() and dt.get_tree().get_nodes_in_group("drivable").is_empty()
		and dt.get_viewport().get_camera_3d() == player._cam, "saved at the wheel, the run comes back on foot with no car")
	dt._check(player.carrying == "pager", "the carried goods are restored (%s)" % player.carrying)
	dt._check(GameState.heat > 0.0 and GameState.heat <= want.heat, "the heat is restored (%.1f, saved %.1f)" % [GameState.heat, want.heat])
	# A job on when the run was saved is not resumed: it is dropped, with a notice, and
	# its contact offers it again (Review Focus 1).
	dt._check(want.job == "beat_down" and want.job_people == 1, "the beat-down was on when the run was saved (%s)" % want.job)
	var jobs2 = placed.get("jobs")
	dt._check(GameState.job.is_empty() and jobs2 != null and not jobs2.active() and not jobs2.marker.visible and GameState.dropped_job == want.job,
		"the saved job is dropped on load (%s, dropped %s)" % [GameState.job, GameState.dropped_job])
	dt._check(hud != null and hud.toast_log.has(GameState.JOB_DROPPED_NOTICE), "a toast says the job was dropped")
	dt._check(not GameState.jobs_done.has(want.job) and jobs2.wait_for(want.job) == 0.0, "it isn't done and has no wait on it")
	var dot2 = placed.get("dot")
	dt._check(dot2 != null and dot2.next_job() == want.job and "talk to" in dot2.prompt(player).to_lower(),
		"Dot offers it again: %s" % (dot2.prompt(player) if dot2 else "no dot"))
	dt._check(dt.get_tree().get_nodes_in_group("job_spawn").is_empty() and jobs2.spawned.is_empty()
		and not dt.get_tree().get_nodes_in_group("crew_members").any(func(g): return g.has_meta("job_tag")),
		"no one the job spawned is left in the world")
	var cars2: Array = placed.get("cars", [])
	dt._check(want.cars > 0 and cars2.size() == want.cars, "the parked cars come back (%d, saved %d)" % [cars2.size(), want.cars])
	if want.cars > 1 and cars2.size() == want.cars:
		dt._check(cars2[0].looted and cars2[0].time_left() <= 50.0 and cars2[0].time_left() > 30.0,
			"the car broken into before saving is still looted (%.1f s left)" % cars2[0].time_left())
		dt._check(not cars2[1].looted, "the other cars are ready to break into")
	var spots2: Array = placed.get("tags", [])
	dt._check(want.tag != null and spots2.size() == want.spots, "the tag spots come back (%d, saved %d)" % [spots2.size(), want.spots])
	if want.tag != null:
		var back = null
		for s in spots2:
			if s.spot_xz().distance_to(want.tag) < 0.01:
				back = s
		dt._check(back != null and back.tagged and back.paint_progress() == 1.0 and not back.can.visible,
			"the tag is still on its gate after the restart")
		dt._check(GameState.tags.size() == 1 and spots2.filter(func(s): return s.tagged).size() == 1,
			"only the tagged gate is tagged (%d tags)" % GameState.tags.size())
	var turf2 = dt.get_parent().turf
	dt._check(want.biz_zone != "" and turf2.owner_of(want.biz_zone) == "player",
		"the bodega's zone, taken before the save, stays the player's (%s: %s)" % [want.biz_zone, turf2.owner_of(want.biz_zone)])
	dt._check(want.crew_zone != "" and turf2.owner_of(want.crew_zone) == "vesper" and is_equal_approx(turf2.control(want.crew_zone), 30.0),
		"the crew zone is still the crew's with the control taken (%.0f)" % turf2.control(want.crew_zone))
	dt._check(GameState.turf == want.turf, "every zone's owner and control come back")
	dt._check(GameState.crews == {"vesper": {"hostile": true}}, "the crew is still provoked (%s)" % [GameState.crews])
	# Task 27: the milestones come back, and loading them shows no banner again, even
	# after a few of GameState's checks.
	await dt.get_tree().create_timer(GameState.MILESTONE_POLL * 3.0).timeout
	dt._check(player.carrying == "pager" and player._load.bag.node.visible and not player._load.box.on, "and the goods are seen in their hand")
	dt._check(GameState.milestones == want.milestones and not want.milestones.is_empty(),
		"the milestones reached survive the restart (%s, saved %s)" % [GameState.milestones, want.milestones])
	dt._check(hud != null and hud.milestone_log.is_empty(), "no milestone banner fires again on load (%s)" % [hud.milestone_log if hud else "no hud"])
	dt._check(not GameState.on_title and dt.get_parent().title == null, "the reloaded scene goes straight into play, no title")
	if dt._failures.is_empty():
		_start_m1_pass(dt)
	if not from_m1:
		dt._finish_continue_check()

## Puts a copy of the M1 save in place and starts the scene from it, as a cold launch would.
func _start_m1_pass(dt: Node) -> void:
	SaveGame.erase()
	DirAccess.make_dir_recursive_absolute(M1_SAVE.get_base_dir())
	var copied := DirAccess.copy_absolute(M1_FIXTURE, M1_SAVE) == OK
	dt._check(copied, "the M1 save is copied to a scratch file")
	if not copied:
		return
	from_m1 = true
	(func() -> void:
		_forget_run()
		dt.get_tree().reload_current_scene()).call_deferred()

## Third pass: the scene was built from the M1 save.
func _m1_pass(dt: Node) -> void:
	var player: CharacterBody3D = dt.player
	var turf = dt.get_parent().turf
	dt._check(GameState.cash == 1234 and GameState.stash == 5678, "the M1 run's cash and stash are kept ($%d, $%d)" % [GameState.cash, GameState.stash])
	dt._check(player.inventory.melee == "bat" and player.inventory.gun == "handgun" and player.inventory.ammo.get("handgun", 0) == 32,
		"so are the bat and the handgun with 32 rounds (%s)" % [player.inventory.to_save()])
	dt._check(turf.owner_of("z23") == "player" and GameState.protection.get("z23") == 120, "z23 is still held, with its $120 of protection (%s)" % [GameState.protection])
	var levels := []
	for id in ["bodega", "laundromat", "pizzeria"]:
		var biz = dt._placed.get(id)
		levels.append([biz.level, biz.register] if biz != null and biz.owned else [])
	dt._check(levels == [[3, 75], [2, 210], [1, 480]], "the three businesses are owned, with their levels and registers (%s)" % [levels])
	var settled := {"owed": 0, "day": 0}
	dt._check(GameState.bills == {"bodega": settled, "laundromat": settled, "pizzeria": settled}, "with nothing owed yet (%s)" % [GameState.bills])
	var at: Array = JSON.parse_string(FileAccess.get_file_as_string(M1_FIXTURE)).pos
	dt._check(Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(at[0], at[2])) < 1.0,
		"the player is back where M1 left them (%s)" % player.global_position)
	var hud = dt.get_tree().get_first_node_in_group("hud")
	dt._check(hud != null and hud.toast_log.has(SaveGame.GROWN_NOTICE), "a toast says the neighborhood got bigger")
	dt._check(FileAccess.get_file_as_bytes(SaveGame.v2_backup_path()) == FileAccess.get_file_as_bytes(M1_FIXTURE), "the M1 save is kept beside it")
	var main = dt.get_parent()
	var real_write: Callable = MapData.write_fn
	MapData.write_fn = func(_file: String, _bytes: PackedByteArray) -> void: pass
	dt._check(not main.save_run(), "a save that fails says so to the pause menu")
	MapData.write_fn = real_write
	dt._check(main.save_run(), "and so does one that works")
	dt._check(SaveGame.has_notice(SaveGame.read()), "a save before the notice has been seen keeps it for next time")
	dt._check(await _wait_for_notice(dt), "the notice counts as seen after %.0f s in play" % main.NOTICE_SECS)
	main.save_run()
	var saved: Dictionary = SaveGame.read()
	dt._check(not saved.has("notice"), "and then a save drops it")
	dt._check(saved.get("version") == 3.0 and SaveGame.num(saved, "cash") == 1234 and saved.get("job_runs") == {"delivery": 1.0, "steal_order": 1.0},
		"the run saves as version 3 (%s)" % [saved.get("job_runs")])
	dt._finish_continue_check()

## Waits until main.gd says the notice was seen: false if it takes much more than its time.
func _wait_for_notice(dt: Node) -> bool:
	var main = dt.get_parent()
	var steps := 0
	while main._notice_unseen and steps < (main.NOTICE_SECS + 5.0) * Engine.physics_ticks_per_second:
		await dt.get_tree().physics_frame
		steps += 1
	return not main._notice_unseen and steps > (main.NOTICE_SECS - 2.0) * Engine.physics_ticks_per_second

## Clears up after the last pass, so the next check starts from nothing.
static func finish() -> void:
	SaveGame.erase()
	expect = {}
	if from_m1:
		DirAccess.remove_absolute(SaveGame.v2_backup_path())
		DirAccess.remove_absolute(M1_SAVE.get_base_dir())
	from_m1 = false
