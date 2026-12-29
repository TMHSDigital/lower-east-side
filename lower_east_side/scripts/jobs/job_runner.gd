extends Node
## Runs one job (catalog/jobs.gd) at a time: resolves its places when it starts, puts
## its people and cars in the world (through `spawner`), works through its steps, keeps
## its clock, and pays out once at the end. A job fails when its time runs out, the
## player goes down (knocked out, killed or busted), the car it wants is wrecked or the
## player's own corner it is about is taken by a crew; a
## failed job pays nothing and can be taken again. Either way, what it spawned goes.
##
## The job in progress lives in GameState.job so the HUD, the waypoint and the save can
## see it, but a saved job is not resumed: loading drops it (game_state.gd).
## main.gd gives the runner the player, the turf and `resolve`, which turns a step's
## place (a places.gd id or a jobs.gd token such as "@drop") into a spot on the map.

signal step_done(i: int)
signal done(job_id: String)
signal failed(job_id: String, why: String)

const Crowd := preload("res://scripts/crowd.gd")
const JobCatalog := preload("res://scripts/catalog/jobs.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")
const World := preload("res://scripts/world/world.gd")
const Courier := preload("res://scripts/courier.gd")
const DRIVE_REACH := 6.0  # metres: a car stops less precisely than a pair of feet
const FAIL_LINES := {"timeout": "Out of time. The job's off, and so is the pay.",
	"busted": "The cops picked you up. The job's off.",
	"downed": "You went down. The job's off.",
	"wrecked": "The car's wrecked.",
	"lost": "The corner's gone. So is the job.",
	"none": "Nothing going out right now.",
	"needs": "Not this one. Not yet."}
## The HUD objective for a step with no text of its own.
const STEP_TEXT := {&"go": "Get to the spot", &"carry": "Get the package to the drop-off", &"drive_to": "Drive to the spot",
	&"steal_car": "Get yourself a car", &"down": "Put them down (%d left)", &"hold": "Hold the spot (%d s)"}
## The floating title over a step's place.
const STEP_TITLE := {&"go": "JOB", &"carry": "DROP-OFF\npackage", &"drive_to": "DROP THE CAR",
	&"steal_car": "JOB", &"down": "JOB", &"hold": "HOLD HERE"}

var player: Node3D  # player.gd: global_position and in_vehicle()
var turf: Node  # world/turf.gd, credited for jobs with a zone; may be null
## place (String), job (Dictionary), from (Vector2, the contact) -> Vector2 on the map, or
## null when there is no such spot right now.
var resolve := Callable()
## from, to (Vector2) -> metres on foot; the straight line unless main.gd sets the streets.
var walk := func(a: Vector2, b: Vector2) -> float: return a.distance_to(b)
var jobs: Array = JobCatalog.ALL  # tests swap in fixtures
var marker: Interactable  # stands at the current step's place while a job is on
## entry (a jobs.gd spawn entry), at (Vector2), def (the job) -> the nodes it put in the
## world (main.gd's job_spawns.gd). Unset (tests), a job spawns nothing.
var spawner := Callable()
## at (Vector2) -> the turf zone id there, for a job whose zone is "@here".
var zone_of := func(_at: Vector2) -> String: return ""
## Tests: true or false forces a job's roll to come out "trouble" or not; null rolls.
var force_roll = null
## What the job on has put in the world: its people and its car, removed when it ends.
var spawned: Array = []

const PLACE_AGAIN := 2.0
var _has_place := {}  # job id -> [when it was asked, whether there is a spot for it]
var _car: Node  # the parked car the job wants (car_target.gd), while it is on
var _drivable: Node  # that car once it is being driven (vehicles/drivable_car.gd)

func _ready() -> void:
	add_to_group("job_runner")
	marker = JobMarker.new()
	marker.top_level = true
	add_child(marker)
	GameState.player_downed.connect(_on_player_downed)
	_show_marker()

## True while a job is on.
func active() -> bool:
	return not GameState.job.is_empty()

## The definition of the job on, or {}.
func current() -> Dictionary:
	return JobCatalog.by_id(str(GameState.job.get("id", "")), jobs) if active() else {}

## The step the player is on, or {}.
func current_step() -> Dictionary:
	var def := current()
	if def.is_empty():
		return {}
	var i: int = GameState.job.step
	return def.steps[i] if i < def.steps.size() else {}

## Where the current step is, on the ground, or null. For a down step, the nearest of
## the job's people still standing, so the arrow follows whoever is left to put down.
func step_place():
	if not active():
		return null
	var p: Array = GameState.job.places[GameState.job.step]
	var at := Vector2(p[0], p[1])
	if current_step().get("kind") == &"down":
		var best := INF
		var found = null
		for n in spawned:
			if n is Node3D and n.has_meta("job_tag") and _standing(n):
				var q := Vector2(n.global_position.x, n.global_position.z)
				if q.distance_squared_to(at) < best:
					best = q.distance_squared_to(at)
					found = q
		if found != null:
			return found
	return at

## Seconds left on the job's clock, or -1 for a job with no time limit (or none on).
func time_left() -> float:
	return float(GameState.job.get("left", -1.0)) if active() else -1.0

## The HUD's line for the current step.
func objective() -> String:
	var s := current_step()
	if s.is_empty():
		return ""
	var t: String = s.get("text", STEP_TEXT.get(s.kind, ""))
	if not "%d" in t:
		return t
	if s.kind == &"down":
		return t % maxi(_downs_needed(GameState.job.step) - int(GameState.job.get("downs", 0)), 0)
	if s.kind == &"hold":
		return t % ceili(s.seconds - float(GameState.job.get("held", 0.0)))
	return t.replace("%d", "")

## Seconds before a job is offered again after it last ended; 0 when it can be taken.
static func wait_for(job_id: String) -> float:
	return float(GameState.job_wait.get(job_id, 0.0))

## What stops a job being offered now, as the contact's line; "" when nothing does. A
## job that `needs` a zone waits until the player holds one.
func blocked_line(def: Dictionary) -> String:
	if def.get("needs", "") == "zone" and not holds_a_zone():
		return def.get("lines", {}).get("needs", FAIL_LINES.needs)
	return ""

## True while the player holds at least one turf zone.
static func holds_a_zone() -> bool:
	for st in GameState.turf.values():
		if typeof(st) == TYPE_DICTIONARY and st.get("owner") == "player":
			return true
	return false

## Whether a job's roll comes out "trouble": the job's own generator in the fixed world
## (world.gd), mixed with how many jobs are done, so the same point in a run always
## rolls the same. force_roll overrides it for tests.
func rolls_trouble(def: Dictionary) -> bool:
	if force_roll != null:
		return bool(force_roll)
	var rng := World.rng_for(str(def.roll))
	rng.seed = hash([rng.seed, GameState.jobs_done.size()])
	return rng.randf() < float(def.get("chance", 0.5))

## Starts a job. False, with nothing started, when another job is on, the job is
## unknown or blocked (blocked_line), or one of its places can't be found right now
## (no drop-off in range).
func start(job_id: String) -> bool:
	if active():
		return false
	var def := JobCatalog.by_id(job_id, jobs)
	if def.is_empty():
		return false
	if blocked_line(def) != "":
		GameState.toast.emit(blocked_line(def))
		return false
	var contact := ContactCatalog.by_id(def.contact)
	var from = _resolve(contact.get("place", ""), def, Vector2.ZERO)
	if from == null:
		from = Vector2.ZERO
	var places := []
	for s in def.steps:
		var at = from if s.place == "@contact" else _resolve(s.place, def, from)
		if at == null:
			GameState.toast.emit(def.get("lines", {}).get("none", FAIL_LINES.none))
			return false
		places.append([at.x, at.y])
	var spawn_at := []
	for e in def.get("spawn", []):
		var at = null
		var i: int = def.steps.map(func(st): return st.place).find(e.place)
		if i >= 0:
			at = Vector2(places[i][0], places[i][1])  # the same spot as the step's
		else:
			at = from if e.place == "@contact" else _resolve(e.place, def, from)
		if at == null:
			GameState.toast.emit(def.get("lines", {}).get("none", FAIL_LINES.none))
			return false
		spawn_at.append([at.x, at.y])
	var zone: String = def.zone
	if zone == "@here":
		zone = zone_of.call(Vector2(places[0][0], places[0][1]))
	var corner := ""  # the blocks of the player's that have to stay theirs
	if def.get("needs", "") == "zone":
		corner = zone_of.call(Vector2(places[0][0], places[0][1]))
		if turf == null or turf.owner_of(corner) != "player":
			corner = ""
	var flags := []
	if str(def.get("roll", "")) != "" and rolls_trouble(def):
		flags.append("trouble")
	var pay: int = def.pay
	var secs: float = def.seconds
	var dist := 0.0
	if def.get("by_walk", false):
		for i in def.steps.size():
			if def.steps[i].place != "@contact":
				dist = walk.call(from, Vector2(places[i][0], places[i][1]))
				break
		pay = Courier.pay_for(dist)
		secs = Courier.time_for(dist)
	GameState.job = {"id": def.id, "step": 0, "left": secs if secs > 0.0 else -1.0, "places": places, "pay": pay,
		"held": 0.0, "downs": 0, "package": def.steps.any(func(s): return s.kind == &"carry"),
		"zone": zone, "flags": flags, "spawn_at": spawn_at, "spawned": [], "step_t": 0.0, "killed": false, "car": false, "corner": corner}
	if def.get("start_heat", 0.0) > 0.0:
		GameState.add_heat(def.start_heat)
	if def.has("against"):
		CrewCatalog.provoke(str(def.against))  # a job against a crew turns it for good
	if def.get("by_walk", false):
		GameState.toast.emit("%s: %d m away by the streets. You've got %d s." % [def.title, roundi(dist), roundi(secs)])
	elif secs > 0.0:
		GameState.toast.emit("%s: you've got %d s." % [def.title, roundi(secs)])
	else:
		GameState.toast.emit("%s: %s." % [def.title, objective()])
	_enter_step()
	return true

## Whether a job on a crew's ground has a spot there now. Once the crew holds none, or none with
## what the job needs, it has nowhere to go. Asked again every PLACE_AGAIN seconds at most: a
## contact's prompt asks each frame.
func has_place(def: Dictionary) -> bool:
	if not resolve.is_valid():
		return true
	var now := Time.get_ticks_msec() / 1000.0
	var held: Array = _has_place.get(def.id, [])
	if held.is_empty() or now - held[0] > PLACE_AGAIN:
		var ok: bool = def.steps.all(func(s): return not str(s.place).begins_with("@crew") or _resolve(s.place, def, Vector2.ZERO) != null)
		held = [now, ok]
		_has_place[def.id] = held
	return held[1]

func _resolve(place: String, def: Dictionary, from: Vector2):
	if not resolve.is_valid():
		return null
	var at = resolve.call(place, def, from)
	return at if at is Vector2 else null

func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		tick(delta, Vector3.INF, false)
		return
	var car = player.get("vehicle")
	tick(delta, player.global_position, player.has_method("in_vehicle") and player.in_vehicle(), car if car is Node else null)

## One step of the clock, deterministic for tests: the cooldowns run down, the job's
## clock runs down (failing it at 0), its people come when they are due, and the
## current step finishes if the player at `at` (in `car`, or on foot) has done it.
func tick(delta: float, at: Vector3, in_car: bool, car: Node = null) -> void:
	for k in GameState.job_wait.keys():
		GameState.job_wait[k] = float(GameState.job_wait[k]) - delta
		if GameState.job_wait[k] <= 0.0:
			GameState.job_wait.erase(k)
	if not active():
		return
	var job: Dictionary = GameState.job
	if job.left >= 0.0:
		job.left = maxf(job.left - delta, 0.0)
		if job.left <= 0.0:
			fail("timeout")
			return
	if str(job.get("corner", "")) != "" and turf != null and turf.owner_of(job.corner) != "player":
		fail("lost")
		return
	var s := current_step()
	if s.is_empty():
		return
	job.step_t = float(job.get("step_t", 0.0)) + delta
	_spawn_due()
	if not active():
		return
	if car != null and _is_job_car(car):
		_drivable = car
		if "kept" in car:
			car.kept = true  # or it would be back at its first curb once they are far off (#134)
	if _drivable != null and is_instance_valid(_drivable) and _drivable.has_method("is_wrecked") and _drivable.is_wrecked():
		fail("wrecked")
		return
	var here := Vector2(at.x, at.z)
	var dist: float = here.distance_to(step_place()) if at != Vector3.INF else INF
	var finished := false
	match s.kind:
		&"go":
			finished = dist <= JobCatalog.REACH
		&"carry":
			finished = job.package and dist <= JobCatalog.REACH
		&"drive_to":
			finished = in_car and dist <= DRIVE_REACH and (not job.get("car", false) or _is_job_car(car))
		&"steal_car":
			finished = in_car and (not job.get("car", false) or _is_job_car(car))
		&"down":
			finished = int(job.downs) >= _downs_needed(int(job.step))
		&"hold":
			if dist <= float(s.get("radius", JobCatalog.HOLD_RADIUS)):
				job.held = float(job.held) + delta
			else:
				job.held = 0.0  # stepping out starts the hold again
			finished = job.held >= float(s.seconds)
	if finished:
		_next_step()
	elif s.kind == &"down":
		_show_marker()  # the arrow follows whoever is still standing

func _next_step() -> void:
	var i: int = GameState.job.step
	GameState.job.step = i + 1
	step_done.emit(i)
	_enter_step()

## Moves past any step the job's roll skips, then starts the step it lands on (its
## clock, its people) or finishes the job past the last one.
func _enter_step() -> void:
	var def := current()
	var job: Dictionary = GameState.job
	while int(job.step) < def.steps.size() and _skipped(def.steps[job.step]):
		job.step = int(job.step) + 1
	job.held = 0.0
	job.step_t = 0.0
	if int(job.step) >= def.steps.size():
		_finish()
		return
	var s: Dictionary = def.steps[job.step]
	if s.has("only_if") and not job.get("told", false):
		job.told = true
		var line: String = def.get("lines", {}).get(s.only_if, "")
		if line != "":
			GameState.toast.emit(line)
	_spawn_due()
	_show_marker()

func _skipped(s: Dictionary) -> bool:
	return s.has("only_if") and not GameState.job.get("flags", []).has(s.only_if)

## Downs the job needs by the end of step i: the counts of its down steps so far (the
## skipped ones aside), since every down since the start counts.
func _downs_needed(i: int) -> int:
	var def := current()
	var n := 0
	for k in mini(i + 1, def.steps.size()):
		var s: Dictionary = def.steps[k]
		if s.kind == &"down" and not _skipped(s):
			n += int(s.count)
	return n

## Counts a fighter tagged `tag` down for the job on, at any point while it is on: one
## put down before its down step still counts. `outcome` &"killed" marks the job as a
## killing (kill_pay).
func note_down(tag: String, outcome: StringName = &"") -> void:
	if not active() or tag != GameState.job.id:
		return
	GameState.job.downs = int(GameState.job.downs) + 1
	if outcome == &"killed":
		GameState.job.killed = true

## Marks a fighter as part of the job on, so downing it counts toward a down step.
## Done for every person the job spawns; each counts once, however often it goes down. One who
## runs from the fight and gets away is beaten too, as in a push (world/pushes.gd): there is
## nobody left to put down.
func tag_fighter(f: Node) -> void:
	if not active():
		return
	var tag: String = GameState.job.id
	f.set_meta("job_tag", tag)
	if f.has_signal("downed"):
		var counted := [false]
		f.downed.connect(func(outcome):
			counted[0] = true
			note_down(tag, outcome), CONNECT_ONE_SHOT)
		if f.has_signal("gone"):
			f.gone.connect(func():
				if not counted[0] and active() and GameState.job.id == tag:
					if current_step().get("kind") == &"down":
						GameState.toast.emit("Ran for it, and won't be back. That counts.")
					note_down(tag), CONNECT_ONE_SHOT)

## Puts out the spawn entries due on the current step: those whose delay has passed.
func _spawn_due() -> void:
	var def := current()
	var job: Dictionary = GameState.job
	var entries: Array = def.get("spawn", [])
	for k in entries.size():
		var e: Dictionary = entries[k]
		if int(e.step) != int(job.step) or job.spawned.has(k) or float(job.step_t) < float(e.get("delay", 0.0)):
			continue
		job.spawned.append(k)
		if not spawner.is_valid():
			continue
		var at := Vector2(job.spawn_at[k][0], job.spawn_at[k][1])
		for n in spawner.call(e, at, def):
			if n is Node:
				_adopt(n, e)

## Takes a node the spawner made into the job: the car the job wants, or a person tagged
## for its down steps. Everything goes in group "job_spawn".
func _adopt(n: Node, e: Dictionary) -> void:
	spawned.append(n)
	n.add_to_group("job_spawn")
	if e.what == &"car":
		n.set_meta("job_tag", GameState.job.id)
		_car = n
		GameState.job.car = true
	else:
		tag_fighter(n)

## True for the car the job spawned, parked or being driven.
func _is_job_car(car: Node) -> bool:
	if car == null or not is_instance_valid(car) or _car == null:
		return false
	if car == _car or car == _drivable:
		return true
	var from = car.get("origin")
	return from != null and is_instance_valid(from) and from == _car

func _standing(n: Node) -> bool:
	if not is_instance_valid(n) or n.is_queued_for_deletion():
		return false
	var h = n.get("health")
	return h == null or not h.is_down()

## Removes everything the job put in the world. A car the player stole stays where it
## is (it is theirs to drive or leave); the parked car it was taken from goes.
func _clear_spawns() -> void:
	for n in spawned:
		if is_instance_valid(n) and not n.is_queued_for_deletion():
			if n.is_inside_tree():
				n.queue_free()
			else:
				n.free()
	spawned = []
	if _drivable != null and is_instance_valid(_drivable) and "kept" in _drivable:
		_drivable.kept = false
	_car = null
	_drivable = null

## Pays out the job on, once: the job is cleared before anything is paid, so a second
## call (or a signal firing twice) finds nothing to pay.
func _finish() -> void:
	var def := current()
	if def.is_empty():
		return
	var pay: int = GameState.job.pay
	var zone := str(GameState.job.get("zone", def.zone))
	var last: Array = GameState.job.places.back() if def.type == &"delivery" and not GameState.job.get("places", []).is_empty() else []
	var killed: bool = GameState.job.get("killed", false) and def.has("kill_pay")
	GameState.job = {}
	_clear_spawns()
	_cool(def)
	if killed:
		pay = roundi(pay * float(def.kill_pay))
		var line: String = def.get("lines", {}).get("killed", "")
		if line != "":
			GameState.toast.emit(line)
	if not GameState.jobs_done.has(def.id):
		GameState.jobs_done.append(def.id)
	if def.type == &"delivery":
		GameState.deliveries += 1
	if def.rep_gain > 0:
		GameState.add_rep(def.rep_gain, "job")
	for key in def.get("also_rep", []):
		GameState.add_rep_for(key)
	if def.heat > 0.0:
		GameState.add_heat(def.heat)
	if zone != "" and turf != null and is_instance_valid(turf):
		turf.credit(zone, &"job")
	_show_marker()
	GameState.add_cash(pay, def.get("paid", def.title.to_lower()))
	if not last.is_empty() and turf != null and is_instance_valid(turf):
		_package_counts(zone_of.call(Vector2(last[0], last[1])))
	done.emit(def.id)

## A package delivered on blocks nobody holds counts toward taking them (turf.gd).
func _package_counts(zone: String) -> void:
	if zone == "" or turf.owner_of(zone) != "":
		return
	turf.credit(zone, &"package")
	if turf.owner_of(zone) == "":
		GameState.toast.emit("These blocks are getting to know you (%d of 100)." % roundi(turf.control(zone)))

## Ends the job on with no pay: why is "timeout", "busted", "downed", "wrecked" or "lost" (or
## "stopped"). Everything it spawned goes.
func fail(why: String) -> void:
	var def := current()
	if def.is_empty():
		return
	GameState.job = {}
	_clear_spawns()
	_cool(def)
	_show_marker()
	GameState.toast.emit(def.get("lines", {}).get(why, FAIL_LINES.get(why, "The job's off.")))
	failed.emit(def.id, why)

func _cool(def: Dictionary) -> void:
	if def.get("cooldown", 0.0) > 0.0:
		GameState.job_wait[def.id] = float(def.cooldown)

func _on_player_downed(outcome: StringName) -> void:
	if active():
		fail("busted" if outcome == &"busted" else "downed")

func _show_marker() -> void:
	if marker == null:
		return
	var at = step_place()
	var s := current_step()
	marker.visible = at != null and s.get("kind") != &"steal_car" and s.get("kind") != &"down"
	if at != null:
		marker.global_position = Vector3(at.x, 0.0, at.y)  # the waypoint points here even when hidden
	if marker.visible:
		marker.label.text = s.get("title", STEP_TITLE.get(s.kind, "JOB"))
		marker.waiting.visible = s.kind == &"carry"

## The spot the current step is at: a floating title, and someone waiting for a package.
class JobMarker extends Interactable:
	var waiting: Node3D

	func _ready() -> void:
		setup("JOB", Color(0.75, 0.55, 0.3), Vector3(0.6, 0.6, 0.6))
		marker.visible = false
		label.position.y = 3.2
		waiting = Node3D.new()
		add_child(waiting)
		var guy := Crowd.person(Crowd.STREET.job)
		if guy:
			waiting.add_child(guy)
