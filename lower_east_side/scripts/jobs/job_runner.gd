extends Node
## Runs one job (catalog/jobs.gd) at a time: resolves its places when it starts, works
## through its steps, keeps its clock, and pays out once at the end. A job fails when
## its time runs out or the player goes down (knocked out, killed or busted); a failed
## job pays nothing and can be taken again.
##
## The job in progress lives in GameState.job so the HUD, the waypoint and the save can
## see it, but a saved job is not resumed: loading drops it (game_state.gd).
## main.gd gives the runner the player, the turf and `resolve`, which turns a step's
## place (a places.gd id or a jobs.gd token such as "@drop") into a spot on the map.

signal step_done(i: int)
signal done(job_id: String)
signal failed(job_id: String, why: String)

const JobCatalog := preload("res://scripts/catalog/jobs.gd")
const ContactCatalog := preload("res://scripts/catalog/contacts.gd")
const Courier := preload("res://scripts/courier.gd")
const DRIVE_REACH := 6.0  # metres: a car stops less precisely than a pair of feet
const FAIL_LINES := {"timeout": "Out of time. The job's off, and so is the pay.",
	"busted": "The cops picked you up. The job's off.",
	"downed": "You went down. The job's off.",
	"none": "Nothing going out right now."}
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

## Where the current step is, on the ground, or null.
func step_place():
	if not active():
		return null
	var p: Array = GameState.job.places[GameState.job.step]
	return Vector2(p[0], p[1])

## Seconds left on the job's clock, or -1 for a job with no time limit (or none on).
func time_left() -> float:
	return float(GameState.job.get("left", -1.0)) if active() else -1.0

## The HUD's line for the current step.
func objective() -> String:
	var s := current_step()
	if s.is_empty():
		return ""
	if s.has("text"):
		return s.text
	var t: String = STEP_TEXT.get(s.kind, "")
	if s.kind == &"down":
		return t % maxi(s.count - int(GameState.job.get("downs", 0)), 0)
	if s.kind == &"hold":
		return t % ceili(s.seconds - float(GameState.job.get("held", 0.0)))
	return t

## Seconds before a job is offered again after it last ended; 0 when it can be taken.
static func wait_for(job_id: String) -> float:
	return float(GameState.job_wait.get(job_id, 0.0))

## Starts a job. False, with nothing started, when another job is on, the job is
## unknown, or one of its places can't be found right now (no drop-off in range).
func start(job_id: String) -> bool:
	if active():
		return false
	var def := JobCatalog.by_id(job_id, jobs)
	if def.is_empty():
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
		"held": 0.0, "downs": 0, "package": def.steps.any(func(s): return s.kind == &"carry")}
	if def.get("start_heat", 0.0) > 0.0:
		GameState.add_heat(def.start_heat)
	if def.get("by_walk", false):
		GameState.toast.emit("%s: %d m away by the streets. You've got %d s." % [def.title, roundi(dist), roundi(secs)])
	elif secs > 0.0:
		GameState.toast.emit("%s: you've got %d s." % [def.title, roundi(secs)])
	else:
		GameState.toast.emit("%s: %s." % [def.title, objective()])
	_show_marker()
	return true

func _resolve(place: String, def: Dictionary, from: Vector2):
	if not resolve.is_valid():
		return null
	var at = resolve.call(place, def, from)
	return at if at is Vector2 else null

func _process(delta: float) -> void:
	if player == null or not is_instance_valid(player):
		tick(delta, Vector3.INF, false)
		return
	tick(delta, player.global_position, player.has_method("in_vehicle") and player.in_vehicle())

## One step of the clock, deterministic for tests: the cooldowns run down, the job's
## clock runs down (failing it at 0), and the current step finishes if the player at
## `at` (in a car or not) has done it.
func tick(delta: float, at: Vector3, in_car: bool) -> void:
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
	var s := current_step()
	if s.is_empty():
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
			finished = in_car and dist <= DRIVE_REACH
		&"steal_car":
			finished = in_car
		&"down":
			finished = int(job.downs) >= int(s.count)
		&"hold":
			if dist <= float(s.get("radius", JobCatalog.HOLD_RADIUS)):
				job.held = float(job.held) + delta
			else:
				job.held = 0.0  # stepping out starts the hold again
			finished = job.held >= float(s.seconds)
	if finished:
		_next_step()

func _next_step() -> void:
	var i: int = GameState.job.step
	GameState.job.step = i + 1
	GameState.job.held = 0.0
	GameState.job.downs = 0
	step_done.emit(i)
	if GameState.job.step >= current().steps.size():
		_finish()
	else:
		_show_marker()

## Counts a fighter down for the job tagged `tag`, while a down step is on.
func note_down(tag: String) -> void:
	if not active() or tag != GameState.job.id or current_step().get("kind") != &"down":
		return
	GameState.job.downs = int(GameState.job.downs) + 1

## Marks a fighter as part of the job on, so downing it counts toward a down step.
## The spawn hook for jobs that put people in the world (Task 24's spawn lists).
func tag_fighter(f: Node) -> void:
	if not active():
		return
	var tag: String = GameState.job.id
	f.set_meta("job_tag", tag)
	if f.has_signal("downed"):
		f.downed.connect(func(_outcome): note_down(tag), CONNECT_ONE_SHOT)

## Pays out the job on, once: the job is cleared before anything is paid, so a second
## call (or a signal firing twice) finds nothing to pay.
func _finish() -> void:
	var def := current()
	if def.is_empty():
		return
	var pay: int = GameState.job.pay
	GameState.job = {}
	_cool(def)
	if not GameState.jobs_done.has(def.id):
		GameState.jobs_done.append(def.id)
	if def.type == &"delivery":
		GameState.deliveries += 1
	if def.rep_gain > 0:
		GameState.add_rep(def.rep_gain, "job")
	if def.heat > 0.0:
		GameState.add_heat(def.heat)
	if def.zone != "" and turf != null and is_instance_valid(turf):
		turf.credit(def.zone, &"job")
	_show_marker()
	GameState.add_cash(pay, def.get("paid", def.title.to_lower()))
	done.emit(def.id)

## Ends the job on with no pay: why is "timeout", "busted" or "downed" (or "stopped").
func fail(why: String) -> void:
	var def := current()
	if def.is_empty():
		return
	GameState.job = {}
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
		var guy := Art.person({"Azul": Color(0.25, 0.3, 0.45), "Blanco": Color(0.7, 0.68, 0.62), "Negro": Color(0.12, 0.1, 0.1)})
		if guy:
			waiting.add_child(guy)
			Art.animate(guy, false)
