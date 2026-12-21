extends RefCounted
## Task 23: contacts and the job framework. The catalogs validate (every place exists,
## every step kind is known); the runner works through each kind of step in order,
## fails on the clock, a knockout and a bust, and pays a finished job exactly once;
## contacts show up by rep and offer the next job; the waypoint and HUD follow the job.

const GROUP := "jobs"

const FIXTURES: Array[Dictionary] = [
	# Every step kind in one job, untimed.
	{"id": "fx_all", "contact": "dot", "type": &"beat_down", "title": "Everything", "brief": "All of it.",
		"rep_req": 0, "pay": 300, "rep_gain": 40, "heat": 10.0, "zone": "z_fx", "seconds": 0.0,
		"steps": [
			{"kind": &"go", "place": "bodega", "seconds": 0.0, "count": 0},
			{"kind": &"carry", "place": "@drop", "seconds": 0.0, "count": 0},
			{"kind": &"drive_to", "place": "fence", "seconds": 0.0, "count": 0},
			{"kind": &"steal_car", "place": "@contact", "seconds": 0.0, "count": 0},
			{"kind": &"down", "place": "@contact", "seconds": 0.0, "count": 2},
			{"kind": &"hold", "place": "bodega", "seconds": 5.0, "count": 0, "radius": 4.0}],
		"spawn": [{"what": &"crew", "place": "@contact", "step": 4, "count": 2}]},
	# A timed one, to fail.
	{"id": "fx_timed", "contact": "dot", "type": &"collect", "title": "Quick", "brief": "Fast.",
		"rep_req": 0, "pay": 100, "rep_gain": 10, "heat": 0.0, "zone": "", "seconds": 10.0,
		"steps": [{"kind": &"go", "place": "fence", "seconds": 0.0, "count": 0}]},
	# Locked behind rep level 1.
	{"id": "fx_later", "contact": "dot", "type": &"defend", "title": "Later", "brief": "Not yet.",
		"rep_req": 1, "pay": 50, "rep_gain": 5, "heat": 0.0, "zone": "", "seconds": 0.0,
		"steps": [{"kind": &"hold", "place": "fence", "seconds": 3.0, "count": 0}]},
]

## Where the fixtures' places are (the stub resolver).
const SPOTS := {"bodega": Vector2(10, 0), "@drop": Vector2(0, 150), "fence": Vector2(-40, 20), "dot": Vector2(0, 0)}

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.cash, gs.rep, gs.heat, gs.job, gs.job_wait.duplicate(), gs.jobs_done.duplicate(), gs.contacts_met.duplicate(),
		gs.deliveries, gs.busts, gs.heat_scale, gs.stash]
	gs.cash = 0
	gs.rep = 0
	gs.heat = 0.0
	gs.heat_scale = 1.0
	gs.job = {}
	gs.job_wait = {}
	gs.jobs_done = []
	gs.contacts_met = []
	_catalogs(t)
	_steps(t, gs)
	_failures(t, gs)
	_contacts(t, gs)
	_repeat_order(t, gs)
	_waypoint_and_hud(t)
	gs.cash = saved[0]
	gs.rep = saved[1]
	gs.heat = saved[2]
	gs.job = saved[3]
	gs.job_wait = saved[4]
	gs.jobs_done = saved[5]
	gs.contacts_met = saved[6]
	gs.deliveries = saved[7]
	gs.busts = saved[8]
	gs.heat_scale = saved[9]
	gs.stash = saved[10]
	gs._bust_grace = 0.0
	gs.rep_changed.emit(gs.rep)
	t._finished.append(GROUP)

static func _catalogs(t: SceneTree) -> void:
	var Jobs = load("res://scripts/catalog/jobs.gd")
	var Contacts = load("res://scripts/catalog/contacts.gd")
	var Places = load("res://scripts/catalog/places.gd")
	var Courier = load("res://scripts/courier.gd")
	for j in Jobs.ALL:
		var bad: Array = Jobs.problems(j)
		t._check(bad.is_empty(), "job %s validates %s" % [j.id, bad])
	for j in FIXTURES + REPEAT_FIXTURES:
		t._check(Jobs.problems(j).is_empty(), "fixture %s validates (tokens and places.gd ids both count) %s" % [j.id, Jobs.problems(j)])
	t._check(Jobs.ALL[0].id == "delivery", "the delivery is the first job (test_jobs_content.gd checks the rest)")
	var d: Dictionary = Jobs.by_id("delivery")
	t._check(d.contact == "lenny" and d.rep_req == 0 and d.type == &"delivery" and d.get("repeat", false), "the delivery is Lenny's, at rep 0, and repeats")
	t._check(is_equal_approx(d.start_heat, Courier.PICKUP_HEAT) and is_equal_approx(d.cooldown, Courier.COOLDOWN),
		"the delivery keeps the courier's pickup heat and cooldown")
	var typo: Dictionary = FIXTURES[0].duplicate(true)
	typo.steps[0].kind = &"teleport"
	typo.steps[1].place = "nowhere"
	typo.contact = "nobody"
	var found: Array = Jobs.problems(typo)
	t._check(found.size() == 3 and found.any(func(p): return "teleport" in p) and found.any(func(p): return "nowhere" in p)
		and found.any(func(p): return "nobody" in p), "an unknown step kind, place and contact are each caught %s" % [found])
	var bare: Dictionary = FIXTURES[1].duplicate(true)
	bare.erase("pay")
	bare.steps = []
	t._check(Jobs.problems(bare).size() == 2, "a missing field and no steps are caught %s" % [Jobs.problems(bare)])
	t._check(Contacts.ALL.size() == 2, "Milestone 1 has two contacts")
	for c in Contacts.ALL:
		var place: Dictionary = Places.by_id(c.place)
		t._check(place.get("kind") == "contact" and c.name != "" and c.lines.has("greet") and c.lines.has("busy") and c.lines.has("done"),
			"contact %s stands at a contact place and has every line" % c.id)
	t._check(Contacts.by_id("lenny").place == "courier" and Contacts.by_id("lenny").rep == 0, "contact 1 is the courier, at his old place, from the start")
	t._check(Contacts.by_id("dot").rep == 2, "contact 2 shows up at rep level 2")
	var ids: Array = Places.ALL.map(func(p): return p.id)
	t._check(ids.find("dot") > ids.find("safe_spot"), "contact 2's place comes after the lockup, so no place before it moves")

## A runner on the fixtures with the stub resolver, in the tree.
static func _runner(t: SceneTree) -> Node:
	var r: Node = load("res://scripts/jobs/job_runner.gd").new()
	r.jobs = FIXTURES
	r.resolve = func(place: String, _job: Dictionary, _from: Vector2): return SPOTS.get(place)
	t.root.add_child(r)
	return r

static func _at(xz: Vector2) -> Vector3:
	return Vector3(xz.x, 0.0, xz.y)

static func _steps(t: SceneTree, gs: Node) -> void:
	var r := _runner(t)
	var turf_script := GDScript.new()
	turf_script.source_code = "extends Node\nvar credited := []\nfunc credit(zone_id: String, why: StringName) -> void:\n\tcredited.append([zone_id, why])\n"
	turf_script.reload()
	var turf: Node = turf_script.new()
	r.turf = turf
	var steps_seen: Array = []
	var finished: Array = []
	r.step_done.connect(func(i): steps_seen.append(i))
	r.done.connect(func(id): finished.append(id))
	t._check(r.start("fx_all") and gs.job.id == "fx_all" and gs.job.left < 0.0, "a job starts, untimed when it has no seconds")
	t._check(not r.start("fx_timed") and gs.job.id == "fx_all", "one job at a time")
	t._check(gs.job.places[1] == [0.0, 150.0] and gs.job.places[3] == [0.0, 0.0], "places resolve at the start: a token, and @contact to the contact's spot")
	var far := _at(Vector2(500, 500))
	# go
	r.tick(0.1, far, false)
	t._check(gs.job.step == 0 and steps_seen.is_empty(), "go: away from the place, nothing")
	r.tick(0.1, _at(SPOTS.bodega + Vector2(2.5, 0)), false)
	t._check(gs.job.step == 1 and steps_seen == [0], "go: within 3 m of the place finishes the step")
	# carry
	gs.job.package = false
	r.tick(0.1, _at(SPOTS["@drop"]), false)
	t._check(gs.job.step == 1, "carry: there without the package, nothing")
	gs.job.package = true
	r.tick(0.1, _at(SPOTS["@drop"]), false)
	t._check(gs.job.step == 2 and r.marker.global_position.x == SPOTS.fence.x, "carry: there with the package finishes it; the marker moves on")
	# drive_to
	r.tick(0.1, _at(SPOTS.fence), false)
	t._check(gs.job.step == 2, "drive_to: there on foot, nothing")
	r.tick(0.1, _at(SPOTS.fence + Vector2(4, 0)), true)
	t._check(gs.job.step == 3, "drive_to: there at the wheel finishes it")
	# steal_car
	r.tick(0.1, far, false)
	t._check(gs.job.step == 3, "steal_car: on foot, nothing")
	r.tick(0.1, far, true)
	t._check(gs.job.step == 4, "steal_car: in a car finishes it")
	# down
	var fighter_script := GDScript.new()
	fighter_script.source_code = "extends Node\nsignal downed(outcome: StringName)\n"
	fighter_script.reload()
	var a: Node = fighter_script.new()
	var b: Node = fighter_script.new()
	var stranger: Node = fighter_script.new()
	r.tag_fighter(a)
	r.tag_fighter(b)
	t._check(a.get_meta("job_tag") == "fx_all", "a fighter spawned for the job is tagged with it")
	stranger.downed.emit(&"knocked_out")
	r.note_down("other_job")
	a.downed.emit(&"knocked_out")
	a.downed.emit(&"knocked_out")  # the same one twice counts once
	r.tick(0.1, far, false)
	t._check(gs.job.step == 4 and gs.job.downs == 1, "down: untagged fighters and other jobs don't count, nor one fighter twice")
	b.downed.emit(&"killed")
	r.tick(0.1, far, false)
	t._check(gs.job.step == 5, "down: the count of tagged fighters down finishes it")
	# hold
	r.tick(3.0, _at(SPOTS.bodega + Vector2(3, 0)), false)
	r.tick(0.1, _at(SPOTS.bodega + Vector2(6, 0)), false)
	r.tick(3.0, _at(SPOTS.bodega), false)
	t._check(gs.job.step == 5 and is_equal_approx(gs.job.held, 3.0), "hold: stepping out of the radius starts it again")
	t._check("Hold" in r.objective(), "the objective names the step: " + r.objective())
	var rep0: int = gs.rep
	r.tick(2.5, _at(SPOTS.bodega), false)
	t._check(steps_seen == [0, 1, 2, 3, 4, 5] and finished == ["fx_all"] and gs.job.is_empty(), "hold: staying the seconds finishes the last step and the job")
	t._check(gs.cash == 300 and gs.rep == rep0 + 40 and gs.heat > 0.0 and gs.jobs_done == ["fx_all"] and turf.credited == [["z_fx", &"job"]],
		"done: pays, adds rep and heat, credits the zone and records the job (cash %d rep %d)" % [gs.cash, gs.rep])
	r._finish()
	r.tick(1.0, _at(SPOTS.bodega), false)
	r.fail("timeout")
	t._check(gs.cash == 300 and gs.rep == rep0 + 40 and finished.size() == 1 and turf.credited.size() == 1, "and only once")
	for n in [a, b, stranger, turf]:
		n.free()
	r.free()

static func _failures(t: SceneTree, gs: Node) -> void:
	var r := _runner(t)
	var why: Array = []
	r.failed.connect(func(id, w): why.append([id, w]))
	var cash0: int = gs.cash
	var rep0: int = gs.rep
	# The clock.
	t._check(r.start("fx_timed") and is_equal_approx(gs.job.left, 10.0), "a timed job starts its clock")
	r.tick(9.0, _at(Vector2(500, 0)), false)
	t._check(not gs.job.is_empty() and r.time_left() <= 1.01, "with time left it goes on")
	r.tick(1.5, _at(Vector2(500, 0)), false)
	t._check(gs.job.is_empty() and why == [["fx_timed", "timeout"]] and gs.cash == cash0 and gs.rep == rep0, "out of time: failed, no pay, no rep")
	# A knockout.
	t._check(r.start("fx_timed"), "a failed job can be taken again")
	gs.player_downed.emit(&"knocked_out")
	t._check(gs.job.is_empty() and why[-1] == ["fx_timed", "downed"], "knocked out: failed")
	# A bust (GameState.bust emits player_downed as busted).
	r.start("fx_timed")
	gs._bust_grace = 0.0
	var cash_before: int = gs.cash
	gs.bust()
	t._check(gs.job.is_empty() and why[-1] == ["fx_timed", "busted"] and gs.cash <= cash_before, "busted: failed")
	t._check(not gs.jobs_done.has("fx_timed") and why.size() == 3, "a failed job is not done")
	gs.player_downed.emit(&"killed")
	t._check(why.size() == 3, "going down with no job on fails nothing")
	gs._bust_grace = 0.0
	r.free()

static func _contacts(t: SceneTree, gs: Node) -> void:
	var r := _runner(t)
	var Contact = load("res://scripts/jobs/contact.gd")
	var dot: Node3D = Contact.new()
	dot.configure("dot")
	dot.runner = r
	t.root.add_child(dot)
	var player := Node3D.new()
	gs.rep = 0
	gs.rep_changed.emit(gs.rep)
	t._check(not dot.visible and dot.prompt(player) == "", "below their rep level a contact isn't about")
	dot.use(player)
	t._check(gs.contacts_met.is_empty() and gs.job.is_empty(), "and can't be talked to")
	gs.rep = 300  # level 2
	gs.rep_changed.emit(gs.rep)
	t._check(dot.visible and "talk to dot" in dot.prompt(player).to_lower(), "at their level they are: " + dot.prompt(player))
	gs.jobs_done = []
	t._check(dot.next_job() == "fx_all", "the first job not done is offered")
	gs.jobs_done = ["fx_all", "fx_timed"]
	t._check(dot.next_job() == "fx_later", "done jobs are skipped")
	gs.rep = 0
	t._check(dot.next_job() == "", "a job above the player's rep level isn't offered")
	gs.rep = 300
	gs.jobs_done = ["fx_all", "fx_timed", "fx_later"]
	t._check(dot.next_job() == "" and "Nothing for you today" in dot.prompt(player), "with nothing left the contact says so: " + dot.prompt(player))
	gs.jobs_done = []
	dot.use(player)
	t._check(gs.contacts_met == ["dot"] and gs.job.is_empty() and dot.offered == "fx_all", "the first talk meets them and offers a job")
	t._check("Take the job: Everything ($300)" in dot.prompt(player), "the offer names the job and pay: " + dot.prompt(player))
	dot.use(player)
	t._check(gs.job.get("id") == "fx_all" and dot.offered == "" and gs.contacts_met == ["dot"], "E again takes it")
	var Courier = load("res://scripts/courier.gd")
	var lenny: Node3D = Courier.new()
	lenny.runner = r
	t.root.add_child(lenny)
	t._check("Finish that first" in lenny.prompt(player), "another contact is busy while a job is on: " + lenny.prompt(player))
	t._check(not "Lenny" in dot.prompt(player) and dot.prompt(player).begins_with("Get to the spot"), "the job's own contact says what's next: " + dot.prompt(player))
	r.fail("stopped")
	lenny.free()
	dot.free()
	player.free()
	r.free()
	gs.job = {}
	gs.job_wait = {}

## A contact with a repeatable job listed before a one-off: the one-off comes first, the
## repeatable one once the one-off is done, and its cooldown never hides a one-off.
const REPEAT_FIXTURES: Array[Dictionary] = [
	{"id": "fx_again", "contact": "dot", "type": &"delivery", "title": "Again", "brief": "Over and over.",
		"rep_req": 0, "pay": 20, "rep_gain": 1, "heat": 0.0, "zone": "", "seconds": 0.0, "repeat": true, "cooldown": 30.0,
		"steps": [{"kind": &"go", "place": "fence", "seconds": 0.0, "count": 0}]},
	{"id": "fx_once", "contact": "dot", "type": &"collect", "title": "Once", "brief": "Just this once.",
		"rep_req": 0, "pay": 80, "rep_gain": 5, "heat": 0.0, "zone": "", "seconds": 0.0,
		"steps": [{"kind": &"go", "place": "bodega", "seconds": 0.0, "count": 0}]},
	{"id": "fx_once_later", "contact": "dot", "type": &"collect", "title": "Once more", "brief": "Later on.",
		"rep_req": 3, "pay": 90, "rep_gain": 5, "heat": 0.0, "zone": "", "seconds": 0.0,
		"steps": [{"kind": &"go", "place": "bodega", "seconds": 0.0, "count": 0}]},
]

static func _repeat_order(t: SceneTree, gs: Node) -> void:
	var r := _runner(t)
	r.jobs = REPEAT_FIXTURES
	var Contact = load("res://scripts/jobs/contact.gd")
	var dot: Node3D = Contact.new()
	dot.configure("dot")
	dot.runner = r
	t.root.add_child(dot)
	var player := Node3D.new()
	gs.rep = 300  # level 2: dot is about, fx_once_later (level 3) is not yet
	gs.heat = 0.0
	gs.jobs_done = []
	gs.job_wait = {}
	gs.rep_changed.emit(gs.rep)
	t._check(dot.next_job() == "fx_once", "a one-off job is offered before a repeatable one listed ahead of it")
	gs.job_wait = {"fx_again": 20.0}
	t._check(dot.next_job() == "fx_once" and not "come back" in dot.prompt(player).to_lower(),
		"while the repeatable job cools down, the one-off is still offered: " + dot.prompt(player))
	dot.use(player)
	dot.use(player)
	r.tick(0.0, _at(SPOTS.bodega), false)
	t._check(gs.jobs_done.has("fx_once") and gs.job.is_empty(), "the one-off is taken and done")
	t._check(dot.next_job() == "fx_again", "with the one-off done, the repeatable job is offered")
	t._check("come back" in dot.prompt(player).to_lower(), "and only then does its cooldown say come back: " + dot.prompt(player))
	gs.job_wait = {}
	t._check("talk to" in dot.prompt(player).to_lower(), "off cooldown it is on offer again")
	gs.rep = 700  # level 3
	t._check(dot.next_job() == "fx_once_later", "a one-off that unlocks later comes before the repeatable job again")
	dot.free()
	player.free()
	r.free()
	gs.job = {}
	gs.job_wait = {}

static func _waypoint_and_hud(t: SceneTree) -> void:
	var Waypoint = load("res://scripts/waypoint.gd")
	t._check(Waypoint.overlay("fence", true, true, true) == "push", "an active push outranks everything")
	t._check(Waypoint.overlay("fence", true, true, false) == "job", "the job's next step outranks everything but a push")
	t._check(Waypoint.overlay("bodega", false, true, false) == "job", "even a business to buy")
	t._check(Waypoint.overlay("car", true, false, false) == "protect" and Waypoint.overlay("bodega", true, false, false) == "bodega",
		"with no job, a protection point still comes after the businesses")
	var Hud = load("res://scripts/hud.gd")
	t._check(Hud.job_text("Deliver the package", 42.4) == "DELIVER THE PACKAGE  0:42", "the HUD line: objective and countdown")
	t._check(Hud.job_text("Hold the spot (5 s)", -1.0) == "HOLD THE SPOT (5 S)", "an untimed job shows no clock")
