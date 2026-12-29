extends RefCounted
## Task 24: the five slice jobs. The catalog holds them with their contacts, rep levels
## and timers, and refuses places that can't be found on the map; each job runs through
## the runner with what it spawns: the special order needs its own car and fails when
## it is wrecked; the back rent pays outright or brings two of the crew first (both
## rolls forced); the beat-down pays in full for a knockout and half for a killing (on
## top of the kill heat); the defense needs a zone, brings its waves and counts as a
## push defended. A fighter put down before its down step still counts; going down on a
## job fails it once, with the outcome applied once, and everything spawned goes.

const GROUP := "jobs_content"
const JobCat := preload("res://scripts/catalog/jobs.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const Outcomes := preload("res://scripts/combat/outcomes.gd")
const JobSpawns := preload("res://scripts/jobs/job_spawns.gd")

## Where the stub resolver puts each place.
const SPOTS := {"courier": Vector2(0, 0), "dot": Vector2(5, 0), "order_car": Vector2(40, 0), "garage": Vector2(150, 30),
	"@crew_shop": Vector2(-80, 60), "@crew_mark": Vector2(-90, 70), "@my_zone": Vector2(60, -60), "bodega": Vector2(10, 10)}

## A down step after a go step, its fighter there from the start.
const EARLY: Array[Dictionary] = [
	{"id": "fx_early", "contact": "dot", "type": &"beat_down", "title": "Early", "brief": "Down him whenever.",
		"rep_req": 0, "pay": 100, "rep_gain": 5, "heat": 0.0, "zone": "", "seconds": 0.0,
		"steps": [{"kind": &"go", "place": "bodega", "seconds": 0.0, "count": 0},
			{"kind": &"down", "place": "bodega", "seconds": 0.0, "count": 1}],
		"spawn": [{"what": &"crew", "place": "bodega", "step": 0, "count": 1}]},
]

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.cash, gs.rep, gs.heat, gs.job, gs.job_wait.duplicate(), gs.jobs_done.duplicate(), gs.contacts_met.duplicate(),
		gs.crews.duplicate(true), gs.turf.duplicate(true), gs.heat_scale, gs.stash, gs.busts, gs.weapons.duplicate(), gs.ammo.duplicate()]
	gs.cash = 0
	gs.rep = 0
	gs.heat = 0.0
	gs.heat_scale = 1.0
	gs.job = {}
	gs.job_wait = {}
	gs.jobs_done = []
	gs.crews = {}
	gs.turf = {}
	_catalog(t)
	_steal(t, gs)
	_collect(t, gs, false)
	_collect(t, gs, true)
	_roll(t, gs)
	_beat_down(t, gs)
	_crew_spots(t)
	_order_truck(t)
	_early_down(t, gs)
	_defend(t, gs)
	_corner_lost(t, gs)
	_downed(t, gs)
	gs.cash = saved[0]
	gs.rep = saved[1]
	gs.heat = saved[2]
	gs.job = saved[3]
	gs.job_wait = saved[4]
	gs.jobs_done = saved[5]
	gs.contacts_met = saved[6]
	gs.crews = saved[7]
	gs.turf = saved[8]
	gs.heat_scale = saved[9]
	gs.stash = saved[10]
	gs.busts = saved[11]
	gs.weapons = saved[12]
	gs.ammo = saved[13]
	gs._bust_grace = 0.0
	gs.rep_changed.emit(gs.rep)
	t._finished.append(GROUP)

static func _catalog(t: SceneTree) -> void:
	var Jobs = load("res://scripts/catalog/jobs.gd")
	var Places = load("res://scripts/catalog/places.gd")
	var Rep = load("res://scripts/catalog/rep.gd")
	var ids: Array = Jobs.ALL.map(func(j): return j.id)
	t._check(ids == ["delivery", "steal_order", "collect", "beat_down", "defend"], "the five slice jobs, in order %s" % [ids])
	var want := {"delivery": ["lenny", 0, &"delivery"], "steal_order": ["lenny", 1, &"steal_to_order"], "collect": ["lenny", 2, &"collect"],
		"beat_down": ["dot", 2, &"beat_down"], "defend": ["dot", 3, &"defend"]}
	for j in Jobs.ALL:
		var w: Array = want[j.id]
		t._check(j.contact == w[0] and j.rep_req == w[1] and j.type == w[2], "%s: %s's, at rep level %d, a %s job" % [j.id, w[0], w[1], w[2]])
		t._check(Jobs.problems(j).is_empty(), "%s validates %s" % [j.id, Jobs.problems(j)])
		t._check(j.rep_gain < Rep.LEVELS[1], "%s: its rep (%d) can't take a player from 0 up a level" % [j.id, j.rep_gain])
		if j.id != "delivery":
			t._check(j.seconds > 0.0 and j.pay > 0 and not j.get("repeat", false), "%s: a one-off on a clock, with pay" % j.id)
			t._check(j.get("lines", {}).has_all(["timeout", "busted", "downed"]), "%s: has its own lines for each failure" % j.id)
	t._check(Jobs.by_id("steal_order").lines.wrecked == "The car's wrecked.", "the special order fails on a wreck with its line")
	t._check(Jobs.by_id("collect").against == "vesper" and Jobs.by_id("beat_down").against == "vesper", "the back rent and the beat-down are jobs against the crew")
	t._check(Jobs.by_id("defend").needs == "zone" and Jobs.by_id("defend").also_rep == [&"push_defended"], "the defense needs a zone and counts as a push defended")
	var waves: Array = Jobs.by_id("defend").spawn
	t._check(waves.size() >= 2 and waves.all(func(e): return e.what == &"crew" and e.count >= 2), "the defense brings at least two waves of two")
	# Places the resolver can't turn into a spot are refused (Task 23 review).
	t._check(not Jobs.place_known("cars") and not Jobs.place_known("start"), "a step can't name the row of cars or the start")
	t._check(Jobs.place_known("garage") and Jobs.place_known("order_car") and Jobs.place_known("@crew_shop")
		and Jobs.place_known("@crew_mark") and Jobs.place_known("@my_zone") and Jobs.place_known("bodega"), "the jobs' places and tokens are known")
	var bad: Dictionary = Jobs.by_id("steal_order").duplicate(true)
	bad.steps[0].place = "cars"
	bad.steps[1].erase("kind")
	bad.spawn[0].place = "start"
	var found: Array = Jobs.problems(bad)
	t._check(found.any(func(p): return "place cars" in p) and found.any(func(p): return "place start" in p)
		and found.any(func(p): return "unknown kind" in p), "unplaceable places and a missing step kind are caught %s" % [found])
	var place_ids: Array = Places.ALL.map(func(p): return p.id)
	t._check(place_ids.find("garage") > place_ids.find("dot") and place_ids.find("order_car") > place_ids.find("garage")
		and place_ids.slice(place_ids.size() - 2) == ["garage", "order_car"], "the garage and the order's curb come last, after dot")
	t._check(Places.by_id("garage").kind == "garage" and Places.by_id("order_car").kind == "parking", "a body shop and a curbside spot")

## A runner on the real jobs, with the stub resolver and spawner.
static func _runner(t: SceneTree, made: Array) -> Node:
	var r: Node = load("res://scripts/jobs/job_runner.gd").new()
	r.resolve = func(place: String, _job: Dictionary, _from: Vector2): return SPOTS.get(place)
	r.zone_of = func(_at: Vector2) -> String: return "z23"
	r.spawner = func(entry: Dictionary, at: Vector2, _def: Dictionary) -> Array:
		var out := []
		for k in (1 if entry.what == &"car" else int(entry.count)):
			var n: Node3D = _stub(entry.what).new()
			t.root.add_child(n)
			n.global_position = Vector3(at.x + k, 0.0, at.y)
			out.append(n)
		made.append_array(out)
		return out
	t.root.add_child(r)
	return r

static var _stubs := {}

## Stand-ins: a car (a drivable copy points back at it with `origin`) and a fighter.
static func _stub(what: StringName) -> GDScript:
	if not _stubs.has(what):
		var g := GDScript.new()
		if what == &"car":
			g.source_code = "extends Node3D\nvar origin: Node = null\nvar wrecked := false\nvar kept := false\nfunc is_wrecked() -> bool:\n\treturn wrecked\n"
		else:
			g.source_code = "extends Node3D\nsignal downed(outcome: StringName)\n"
		g.reload()
		_stubs[what] = g
	return _stubs[what]

static func _at(xz: Vector2) -> Vector3:
	return Vector3(xz.x, 0.0, xz.y)

static func _live(made: Array) -> Array:
	return made.filter(func(n): return is_instance_valid(n) and not n.is_queued_for_deletion())

static func _steal(t: SceneTree, gs: Node) -> void:
	var made := []
	var r := _runner(t, made)
	var why := []
	var toasts := []
	r.failed.connect(func(id, w): why.append([id, w]))
	var hear := func(m: String) -> void: toasts.append(m)
	gs.toast.connect(hear)
	var cash0: int = gs.cash
	var rep0: int = gs.rep
	t._check(r.start("steal_order") and made.size() == 1 and made[0].is_in_group("job_spawn") and made[0].get_meta("job_tag") == "steal_order",
		"the special order puts its own car at the curb, tagged for the job")
	var car: Node3D = made[0]
	t._check(r.marker.global_position.distance_to(_at(SPOTS.order_car)) < 0.1, "the arrow shows the car")
	var other: Node3D = _stub(&"car").new()
	t.root.add_child(other)
	r.tick(0.1, other.global_position, true, other)
	t._check(gs.job.step == 0, "any other car won't do")
	var mine: Node3D = _stub(&"car").new()
	mine.origin = car  # what enter_exit.gd's take() makes of a parked car
	t.root.add_child(mine)
	r.tick(0.1, _at(SPOTS.order_car), true, mine)
	t._check(gs.job.step == 1, "taking that car finishes the steal")
	t._check(mine.kept and not other.kept, "and it stays where it is left while the order is on")
	r.tick(0.1, _at(SPOTS.garage), false, null)
	t._check(gs.job.step == 1, "arriving at the garage on foot doesn't count")
	r.tick(0.1, _at(SPOTS.garage), true, other)
	t._check(gs.job.step == 1, "nor in another car")
	r.tick(0.1, _at(SPOTS.garage + Vector2(4, 0)), true, mine)
	t._check(gs.job.is_empty() and gs.jobs_done.has("steal_order") and gs.cash == cash0 + JobCat.by_id("steal_order").pay and gs.rep == rep0 + 40,
		"driving it to the garage pays the job's $%d and 40 rep (cash %d rep %d)" % [JobCat.by_id("steal_order").pay, gs.cash - cash0, gs.rep - rep0])
	t._check(_live(made).is_empty() and is_instance_valid(mine) and not mine.is_queued_for_deletion(),
		"the parked car it spawned is gone; the stolen one stays where it was left")
	t._check(not mine.kept, "but like any other car now")
	# Wrecked on the way.
	made.clear()
	t._check(r.start("steal_order"), "the order can be taken again (the runner doesn't stop it)")
	var again: Node3D = _stub(&"car").new()
	again.origin = made[0]
	t.root.add_child(again)
	r.tick(0.1, _at(SPOTS.order_car), true, again)
	again.wrecked = true
	r.tick(0.1, _at(SPOTS.order_car + Vector2(30, 0)), true, again)
	t._check(gs.job.is_empty() and why[-1] == ["steal_order", "wrecked"] and toasts.has("The car's wrecked."), "a wrecked order fails: \"The car's wrecked.\"")
	t._check(_live(made).is_empty(), "and what it spawned goes")
	# The clock.
	made.clear()
	r.start("steal_order")
	r.tick(241.0, _at(Vector2(500, 500)), false)
	t._check(gs.job.is_empty() and why[-1] == ["steal_order", "timeout"] and _live(made).is_empty(), "out of time: failed, and the car goes")
	gs.toast.disconnect(hear)
	for n in [other, mine, again]:
		n.free()
	r.free()

static func _collect(t: SceneTree, gs: Node, trouble: bool) -> void:
	var made := []
	var r := _runner(t, made)
	r.force_roll = trouble
	var turf_script := GDScript.new()
	turf_script.source_code = "extends Node\nvar credited := []\nfunc credit(zone_id: String, why: StringName) -> void:\n\tcredited.append([zone_id, why])\n"
	turf_script.reload()
	var turf: Node = turf_script.new()
	r.turf = turf
	var toasts := []
	var hear := func(m: String) -> void: toasts.append(m)
	gs.toast.connect(hear)
	gs.crews = {}
	gs.jobs_done = []
	var cash0: int = gs.cash
	var tag := "trouble" if trouble else "no trouble"
	t._check(r.start("collect") and gs.crews.get("vesper", {}).get("hostile") == true, "%s: taking the back rent turns the crew for good" % tag)
	t._check(gs.job.zone == "z23" and made.is_empty(), "%s: the job's zone is the shop's; nobody there yet" % tag)
	r.tick(2.0, _at(SPOTS["@crew_shop"] + Vector2(1, 0)), false)
	t._check(gs.job.step == 0 and "Lean on" in r.objective(), "%s: leaning on the owner takes a few seconds: %s" % [tag, r.objective()])
	r.tick(2.1, _at(SPOTS["@crew_shop"] + Vector2(1, 0)), false)
	if not trouble:
		t._check(gs.job.is_empty() and gs.cash == cash0 + JobCat.by_id("collect").pay and turf.credited == [["z23", &"job"]] and made.is_empty(),
			"no trouble: the owner pays the rent and the zone gets the job's control (%s)" % [turf.credited])
	else:
		t._check(gs.job.step == 1 and made.size() == 2 and made.all(func(n): return n.get_meta("job_tag") == "collect")
			and toasts.has("The owner made a call. Two Vesper Boys just walked up."), "trouble: two of the crew show up, tagged for the job")
		t._check(r.objective() == "Put his friends down (2 left)", "the objective counts them: " + r.objective())
		made[0].downed.emit(&"knocked_out")
		r.tick(0.1, _at(SPOTS["@crew_shop"]), false)
		t._check(gs.job.step == 1 and r.objective() == "Put his friends down (1 left)", "one down, one to go")
		made[1].downed.emit(&"knocked_out")
		r.tick(0.1, _at(Vector2(0, 0)), false)
		t._check(gs.job.step == 2 and r.objective() == "Collect the rent", "both down: back to the owner")
		r.tick(0.1, _at(SPOTS["@crew_shop"]), false)
		t._check(gs.job.is_empty() and gs.cash == cash0 + JobCat.by_id("collect").pay and turf.credited == [["z23", &"job"]] and _live(made).is_empty(),
			"then he pays, the zone is credited and the two are gone")
	gs.toast.disconnect(hear)
	turf.free()
	r.free()

## The roll is the fixed world's, mixed with the jobs done: the same point in a run
## always rolls the same way.
static func _roll(t: SceneTree, gs: Node) -> void:
	var r: Node = load("res://scripts/jobs/job_runner.gd").new()
	var def: Dictionary = load("res://scripts/catalog/jobs.gd").by_id("collect")
	gs.jobs_done = ["delivery"]
	var a: bool = r.rolls_trouble(def)
	t._check(r.rolls_trouble(def) == a, "the same jobs done roll the same way (%s)" % a)
	var seen := {}
	for n in 12:
		gs.jobs_done = range(n).map(func(i): return "j%d" % i)
		seen[r.rolls_trouble(def)] = true
	t._check(seen.size() == 2, "and over a run both ways come up")
	r.force_roll = true
	t._check(r.rolls_trouble(def), "a test can force it")
	r.free()
	gs.jobs_done = []

## The beat-down with the real spawner: a named crew member, hostile, in the world.
static func _beat_down(t: SceneTree, gs: Node) -> void:
	var Jobs = load("res://scripts/catalog/jobs.gd")
	var player_script := GDScript.new()
	player_script.source_code = "extends Node3D\nvar carrying := \"\"\nfunc carry(_what, _other: Variant = null) -> void:\n\tpass\n"
	player_script.reload()
	var player: Node3D = player_script.new()
	player.add_to_group("player")
	t.root.add_child(player)
	player.global_position = Vector3(500, 0, 500)
	for kind in [Damage.MELEE, Damage.GUN]:
		var r: Node = load("res://scripts/jobs/job_runner.gd").new()
		r.resolve = func(place: String, _job: Dictionary, _from: Vector2): return SPOTS.get(place)
		var spawns = JobSpawns.new()
		spawns.holder = t.root
		spawns.player = player
		r.spawner = spawns.make
		t.root.add_child(r)
		gs.cash = 0
		gs.heat = 0.0
		t._check(r.start("beat_down") and r.spawned.size() == 1, "the beat-down puts its man on the street")
		var wick: Node3D = r.spawned[0]
		t._check(wick.is_in_group("crew_members") and wick.crew == "vesper" and wick.hostile_to_player and wick.get_meta("job_name") == "Wick Danner"
			and wick.get_meta("job_tag") == "beat_down", "a Vesper Boy, named Wick Danner, hostile and tagged for the job")
		t._check(Vector2(wick.global_position.x, wick.global_position.z).distance_to(SPOTS["@crew_mark"]) < 0.5, "standing at the job's spot in crew turf")
		t._check(r.objective() == "Put Wick Danner down", "the objective names him")
		wick.health.take(1000.0, kind, player)
		r.tick(0.1, player.global_position, false)
		var heat_kill: float = load("res://scripts/street_rules.gd").HEAT_EVENTS[&"kill"].heat
		var job_heat: float = Jobs.by_id("beat_down").heat
		if kind == Damage.MELEE:
			t._check(gs.job.is_empty() and gs.cash == JobCat.by_id("beat_down").pay and is_equal_approx(gs.heat, job_heat), "a knockout pays in full ($%d), with the job's heat only (%.1f)" % [gs.cash, gs.heat])
		else:
			t._check(gs.job.is_empty() and gs.cash == roundi(JobCat.by_id("beat_down").pay * 0.5), "a killing pays half ($%d)" % gs.cash)
			t._check(is_equal_approx(gs.heat, heat_kill + job_heat), "and the kill heat comes on top, once (%.1f)" % gs.heat)
		t._check(r.spawned.is_empty() and (not is_instance_valid(wick) or wick.is_queued_for_deletion()), "and he is taken away")
		r.free()
	player.free()
	gs.crews = {}

## "One truck, not any truck. Orange, white stripes."
static func _order_truck(t: SceneTree) -> void:
	var spawns = JobSpawns.new()
	spawns.holder = t.root
	var car: Node3D = spawns.make({"what": &"car", "place": "order_car"}, Vector2(900, 900), {})[0]
	var copy: Node3D = car.model_copy()
	t._check(copy != null and copy.get_meta("car") == "pickup89", "Lenny's order is a truck")
	var paint: ShaderMaterial = null
	if copy != null:
		for mi in copy.find_children("*", "MeshInstance3D", true, false):
			for i in mi.mesh.get_surface_count():
				var m := mi.get_surface_override_material(i) as ShaderMaterial
				if m != null and m.get_shader_parameter("striped"):
					paint = m
		copy.free()
	t._check(paint != null and paint.get_shader_parameter("color") == JobSpawns.ORDER_PAINT, "orange with stripes, also once it is driven")
	car.free()

## A job's crew is put down on free ground: never on the player or on each other, even when
## the place itself, or everywhere the job would have liked, is taken.
static func _crew_spots(t: SceneTree) -> void:
	var player := Node3D.new()
	t.root.add_child(player)
	player.global_position = Vector3(700, 0, 700)
	var at := Vector2(700, 700)
	var spawns = JobSpawns.new()
	spawns.holder = t.root
	spawns.player = player
	var none := func(_p: Vector2) -> bool: return false
	var cases := {
		"open ground": func(_p: Vector2) -> bool: return true,
		"a narrow sidewalk": func(p: Vector2) -> bool: return absf(p.y - 700.0) < 0.7,
		"a spot only some metres off": func(p: Vector2) -> bool: return p.x > 704.0,
	}
	for what in cases:
		spawns.can_stand = cases[what]
		for off in [0.0, 6.0]:
			var made: Array = spawns.make({"what": &"crew", "place": "x", "count": 3, "off": off}, at, {})
			var spots := made.map(func(g): return Vector2(g.position.x, g.position.z))
			var ok: bool = spots.size() == 3 and spots.all(func(p): return cases[what].call(p) and p.distance_to(at) >= 0.99)
			for i in spots.size():
				for k in i:
					ok = ok and spots[i].distance_to(spots[k]) >= 0.99
			t._check(ok, "%s, %d m off: three members on free ground, apart from the player and each other (%s)" % [what, off, spots])
			for g in made:
				g.free()
	spawns.can_stand = none
	var stuck: Array = spawns.make({"what": &"crew", "place": "x", "count": 1}, at, {})
	t._check(stuck.size() == 1, "with no free ground at all he still comes, so the job can be finished")
	for g in stuck:
		g.free()
	player.free()

## Review: a fighter tagged for the job and put down before its down step still counts.
static func _early_down(t: SceneTree, gs: Node) -> void:
	var made := []
	var r := _runner(t, made)
	r.jobs = EARLY
	t._check(r.start("fx_early") and made.size() == 1, "a job whose man is out from the first step")
	made[0].downed.emit(&"knocked_out")
	r.tick(0.1, _at(Vector2(300, 300)), false)
	t._check(gs.job.step == 0, "put down on the way, the job is still on its first step")
	r.tick(0.1, _at(SPOTS.bodega), false)
	r.tick(0.1, _at(SPOTS.bodega), false)
	t._check(gs.job.is_empty() and gs.jobs_done.has("fx_early"), "reaching the spot, the down step is already done: the early down counted")
	r.free()

static func _defend(t: SceneTree, gs: Node) -> void:
	var made := []
	var r := _runner(t, made)
	var Contact = load("res://scripts/jobs/contact.gd")
	var dot: Node3D = Contact.new()
	dot.configure("dot")
	dot.runner = r
	t.root.add_child(dot)
	var player := Node3D.new()
	gs.rep = 700  # level 3
	gs.heat = 0.0
	gs.jobs_done = ["beat_down"]
	gs.turf = {"z01": {"owner": "", "control": 0.0, "biz": []}}
	gs.rep_changed.emit(gs.rep)
	t._check(dot.next_job() == "defend", "with the beat-down done, Dot's next job is the defense")
	t._check("don't have a corner" in dot.prompt(player), "holding no zone, Dot says so: " + dot.prompt(player))
	dot.use(player)
	t._check(dot.offered == "" and gs.job.is_empty(), "and doesn't offer it")
	var toasts := []
	var hear := func(m: String) -> void: toasts.append(m)
	gs.toast.connect(hear)
	dot.decline()
	t._check(not toasts.any(func(m): return "shrugs" in m), "walking off isn't a pass")
	t._check(not r.start("defend") and gs.job.is_empty(), "the runner won't start it either")
	gs.toast.disconnect(hear)
	gs.turf.z01.owner = "player"
	t._check("talk to" in dot.prompt(player).to_lower(), "holding a zone, it's on offer: " + dot.prompt(player))
	dot.use(player)
	dot.use(player)
	t._check(gs.job.get("id") == "defend" and made.is_empty(), "taken; nobody comes until the player is there")
	var spot := _at(SPOTS["@my_zone"])
	r.tick(0.1, spot, false)
	t._check(gs.job.step == 1 and "Hold your corner (60 s)" == r.objective(), "at the corner the hold starts: " + r.objective())
	r.tick(2.9, spot, false)
	t._check(made.is_empty(), "the first wave isn't there at once")
	r.tick(0.2, spot, false)
	t._check(made.size() == 2, "the first wave: two of the crew (%d)" % made.size())
	r.tick(20.0, spot, false)
	r.tick(0.1, spot + Vector3(9, 0, 0), false)
	t._check(gs.job.held == 0.0, "stepping out of the spot starts the hold again")
	r.tick(10.0, spot, false)
	t._check(made.size() == 4 and gs.job.step == 1, "the second wave: two more (%d)" % made.size())
	var rep0: int = gs.rep
	var cash0: int = gs.cash
	r.tick(50.0, spot, false)
	t._check(gs.job.is_empty() and gs.cash == cash0 + JobCat.by_id("defend").pay and gs.rep == rep0 + 40 + 30, "held 60 s: pays the job's pay, its rep and a push defended's (%d)" % (gs.rep - rep0))
	t._check(_live(made).is_empty(), "and the waves are gone")
	dot.free()
	player.free()
	r.free()
	gs.turf = {}

## The corner is taken while the job is on, on the way there or while it is held: the job is off (#135).
static func _corner_lost(t: SceneTree, gs: Node) -> void:
	var made := []
	var r := _runner(t, made)
	var turf := Node.new()
	var code := GDScript.new()
	code.source_code = "extends Node\nvar owner_now := \"player\"\nfunc owner_of(id: String) -> String:\n\treturn owner_now if id == \"z23\" else \"\"\nfunc credit(_id, _why) -> void:\n\tpass\n"
	code.reload()
	turf.set_script(code)
	r.turf = turf
	var why := []
	var toasts := []
	r.failed.connect(func(id, w): why.append([id, w]))
	var hear := func(m: String) -> void: toasts.append(m)
	gs.toast.connect(hear)
	gs.turf = {"z23": {"owner": "player", "control": 100.0, "biz": []}}
	var spot := _at(SPOTS["@my_zone"])
	for held in [false, true]:
		turf.owner_now = "player"
		why.clear()
		toasts.clear()
		gs.job_wait = {}
		t._check(r.start("defend"), "the defense is on")
		if held:
			r.tick(0.1, spot, false)
			r.tick(40.0, spot, false)
		t._check(gs.job.get("step") == int(held), "and goes on while the corner is yours")
		var cash: int = gs.cash
		var rep: int = gs.rep
		turf.owner_now = "vesper"
		r.tick(0.1, spot, false)
		t._check(gs.job.is_empty() and why == [["defend", "lost"]] and gs.cash == cash and gs.rep <= rep, "a crew takes it %s: the job fails, with no pay (%s)" % ["while it is held" if held else "on the way there", why])
		t._check(toasts.has(JobCat.by_id("defend").lines.lost) and _live(made).is_empty(), "Dot says so, and nobody is left about")
	turf.owner_now = "vesper"
	t._check(r.start("beat_down"), "a job that is about no corner of yours")
	r.tick(0.1, _at(Vector2(500, 500)), false)
	t._check(gs.job.get("id") == "beat_down", "doesn't mind who has the blocks")
	r.fail("timeout")
	gs.toast.disconnect(hear)
	turf.free()
	r.free()
	gs.turf = {}
	gs.job_wait = {}

## Review Focus 5: going down on a job fails it once, and the outcome is applied once.
static func _downed(t: SceneTree, gs: Node) -> void:
	var made := []
	var r := _runner(t, made)
	var why := []
	r.failed.connect(func(id, w): why.append([id, w]))
	gs.cash = 400
	gs.jobs_done = []
	t._check(r.start("beat_down") and made.size() == 1, "on the beat-down, with $400 on you")
	var out: Dictionary = Outcomes.apply(&"knocked_out", &"rival")
	t._check(out.cash_lost == 100 and gs.cash == 300, "knocked out: a quarter of the cash goes, once ($%d left)" % gs.cash)
	t._check(gs.job.is_empty() and why == [["beat_down", "downed"]] and _live(made).is_empty(), "the job fails once and its man is gone %s" % [why])
	r.tick(1.0, _at(SPOTS["@crew_mark"]), false)
	t._check(gs.cash == 300 and why.size() == 1 and not gs.jobs_done.has("beat_down"), "nothing more is taken or paid")
	r.free()
	gs.crews = {}
