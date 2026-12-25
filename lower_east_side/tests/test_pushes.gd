extends RefCounted
## Task 20: holding turf. When the next push comes (none without a zone bordering a
## crew's, longer at night and after a defense); a push drains a point of control a
## second, and with no player near it runs on without bodies; downing all its members
## ends it with push_defended rep; control at 0 gives the zone back to the crew; its
## time running out ends it. Protection points: one on each zone you hold, $1 every
## 10 s up to $60, collected into the cash on you, gone with the zone. The money
## waiting and the time since the last defense save.

const GROUP := "pushes"
const RoadGrid := preload("res://scripts/road_grid.gd")
const Zones := preload("res://scripts/world/zones.gd")
const Turf := preload("res://scripts/world/turf.gd")
const Pushes := preload("res://scripts/world/pushes.gd")
const ProtectionPoint := preload("res://scripts/world/protection_point.gd")
const Damage := preload("res://scripts/combat/damage.gd")

## Streets every 100 m, as test_turf.gd's grid.
static func _grid_roads() -> RoadGrid:
	var g := RoadGrid.new()
	for k in 6:
		var c := k * 100.0
		g.segs.append([Vector2(c, -50.0), Vector2(c, 550.0), 6.0])
		g.segs.append([Vector2(-50.0, c), Vector2(550.0, c), 6.0])
	g.build()
	return g

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := {"turf": gs.turf.duplicate(true), "crews": gs.crews.duplicate(true), "rep": gs.rep, "cash": gs.cash,
		"protection": gs.protection.duplicate(), "since_defense": gs.since_defense, "elapsed": gs.elapsed}

	# The timing.
	t._check(Pushes.next_push_in(0, false, 9999.0) == INF, "no push while you hold no zone on a crew's border")
	t._check(Pushes.next_push_in(1, false, 9999.0) == Pushes.BASE_WAIT, "one border zone by day: BASE_WAIT")
	t._check(Pushes.next_push_in(1, true, 9999.0) > Pushes.next_push_in(1, false, 9999.0), "longer at night")
	t._check(Pushes.next_push_in(1, false, 100.0) == Pushes.BASE_WAIT + 200.0, "longer for 300 s after a defense (%.0f)" % Pushes.next_push_in(1, false, 100.0))
	t._check(Pushes.next_push_in(1, false, 300.0) == Pushes.BASE_WAIT, "and back to usual once 300 s have passed")
	t._check(Pushes.next_push_in(3, false, 9999.0) < Pushes.BASE_WAIT and Pushes.next_push_in(20, false, 9999.0) == Pushes.MIN_WAIT,
		"more border zones, more often, down to MIN_WAIT")

	# A grid with the crew in one corner; take a zone next to it.
	gs.turf = {}
	gs.crews = {}
	gs.rep = 0
	gs.cash = 0
	gs.protection = {}
	gs.since_defense = 9999.0
	gs.elapsed = 0.0  # day
	var z := Zones.new()
	z.build(_grid_roads(), Rect2(0, 0, 500, 500))
	var turf := Turf.new()
	t.root.add_child(turf)
	turf.setup(z, Vector2(50, 50))
	var pushes := Pushes.new()
	t.root.add_child(pushes)
	pushes.start(turf, null, [{"name": "Test Street", "p": Vector2(250, 250)}])
	t._check(turf.border_zone_ids().is_empty(), "at the start no zone of yours borders the crew")
	var zone := ""
	for q in z.zones:
		if turf.owner_of(q.id) == "" and turf.crew_next_to(q.id) != "":
			zone = q.id
			break
	t._check(zone != "", "a zone nobody holds borders the crew")
	var crew: String = turf.crew_next_to(zone)
	t._check(pushes.points.is_empty(), "no protection point before you hold a zone")
	turf.add_control(zone, 100.0, &"job")
	t._check(turf.owner_of(zone) == "player" and turf.border_zone_ids() == [zone], "taken, it is your border zone")
	var pp = pushes.points.get(zone)
	t._check(pp != null and is_instance_valid(pp) and pp.is_inside_tree(), "taking a zone puts up its protection point")

	# Protection income.
	pp.fill(9.0)
	t._check(pp.register == 0, "nothing before 10 s")
	pp.fill(1.0)
	t._check(pp.register == 1 and gs.protection.get(zone) == 1, "$1 after 10 s, kept in GameState.protection")
	pp.fill(10000.0)
	t._check(pp.register == ProtectionPoint.CAP, "it stops at $60 (%d)" % pp.register)
	pp.use(null)
	t._check(gs.cash == 60 and pp.register == 0, "collecting puts it in the cash on you (%d)" % gs.cash)
	pp.fill(300.0)
	t._check(pushes.fullest_point(30) == pp and pushes.fullest_point(31) == null, "the waypoint finds a point worth collecting")

	# Every zone you hold shares what protection pays, and a zone won or lost counts at once.
	var free_zones: Array = z.zones.filter(func(q): return turf.owner_of(q.id) == "").map(func(q): return q.id)
	for id in free_zones:
		turf.add_control(id, 100.0, &"job")
	var held: int = pushes.points.size()
	t._check(held == free_zones.size() + 1 and held > 1 and pushes.points.values().all(func(q): return q.zones_held == held), "every point knows how many zones you hold (%d)" % held)
	turf.lose_zone(free_zones[0], crew)
	t._check(pushes.points.values().all(func(q): return q.zones_held == held - 1), "and when one is lost")
	for id in free_zones.slice(1):
		turf.lose_zone(id, crew)
		gs.turf[id].owner = ""  # nobody's again, for the checks below
	gs.turf[free_zones[0]].owner = ""
	t._check(pp.zones_held == 1, "back to the one")

	# The schedule: a push comes BASE_WAIT after you first hold a border zone, by day.
	var started := []
	var ended := []
	pushes.push_started.connect(func(id, c): started.append([id, c]))
	pushes.push_ended.connect(func(id, r): ended.append([id, r]))
	pushes.advance(1.0)
	pushes.advance(Pushes.BASE_WAIT - 2.0)
	t._check(started.is_empty(), "no push before BASE_WAIT")
	pushes.advance(1.0)
	t._check(started == [[zone, crew]], "then the crew pushes on your border zone (%s)" % [started])
	var n0 := int(pushes.active.get("standing", 0))
	t._check(n0 >= Pushes.MIN_MEMBERS and n0 <= Pushes.MAX_MEMBERS, "3 to 5 members (%d)" % n0)
	t._check(pushes.members.is_empty(), "with no player near, no bodies")
	for i in 5:
		pushes.advance(1.0)
	t._check(turf.control(zone) == 95.0, "five seconds of push: control 100 -> 95 (%.0f)" % turf.control(zone))
	t._check(not pushes.start_push(zone), "one push at a time")

	# Defended: the members out, every one downed.
	pushes.cancel()
	t._check(pushes.active.is_empty() and pushes.marker == null, "cancel ends it without a word")
	var rep0: int = gs.rep
	t._check(pushes.start_push(zone), "a push can be started on a border zone")
	var made := pushes.spawn_members()
	t._check(made >= 3 and made <= 5 and pushes.members.size() == made, "3 to 5 members gather (%d)" % made)
	t._check(pushes.members.all(func(g): return g.hostile_to_player and g.crew == crew), "hostile, in the crew's colours")
	t._check(turf.guys.is_empty(), "they aren't corner guys (the corner cap is untouched)")
	var at: Vector2 = pushes.active.at
	t._check(pushes.members[0].position.distance_to(Vector3(at.x, 0.1, at.y)) < 0.01, "they gather at the zone's middle")
	for g in pushes.members:
		g.set_physics_process(false)
	pushes.advance(1.0)
	t._check(turf.control(zone) == 94.0, "they stand: still draining (%.0f)" % turf.control(zone))
	var bodies: Array = pushes.members.duplicate()
	for g in bodies:
		g.health.take(1000.0, Damage.MELEE, null)
	pushes.advance(0.25)
	t._check(pushes.active.is_empty() and ended.back() == [zone, &"defended"], "all down: the push is beaten (%s)" % [ended])
	t._check(gs.rep == rep0 + int(gs.RepCatalog.GAINS[&"push_defended"]), "push_defended rep (%d -> %d)" % [rep0, gs.rep])
	t._check(turf.control(zone) == 100.0, "and the zone is yours in full again (%.0f)" % turf.control(zone))
	t._check(gs.since_defense == 0.0, "the clock since the last defense restarts")
	pushes.advance(1.0)
	t._check(pushes._due == Pushes.next_push_in(1, false, 1.0), "the next push is scheduled after the calm (%.0f)" % pushes._due)
	for g in bodies:
		g.free()

	# Faded: its time runs out.
	pushes.start_push(zone)
	gs.turf[zone].control = 100.0
	for i in int(Pushes.PUSH_SECS):
		pushes.advance(1.0)
	t._check(pushes.active.is_empty() and ended.back() == [zone, &"faded"], "after 90 s it fades (%s)" % [ended])
	t._check(turf.control(zone) == 10.0 and turf.owner_of(zone) == "player", "having cost 90 control (%.0f)" % turf.control(zone))

	# Lost: control reaches 0.
	var flips := []
	turf.flipped.connect(func(id, who): flips.append([id, who]))
	pushes.start_push(zone)
	gs.turf[zone].control = 2.0
	pushes.advance(1.0)
	t._check(turf.owner_of(zone) == "player", "at 1 it is still yours")
	pushes.advance(1.0)
	t._check(turf.owner_of(zone) == crew and flips == [[zone, crew]], "at 0 the zone goes back to the crew (%s)" % [flips])
	t._check(ended.back() == [zone, &"lost"] and pushes.active.is_empty(), "and the push is over")
	t._check(not pushes.points.has(zone) and not gs.protection.has(zone), "its protection point goes with it")
	t._check(turf.border_zone_ids().is_empty(), "no border zone: no push is scheduled")
	pushes.advance(1000.0)
	t._check(pushes.active.is_empty(), "and none comes")

	# Save round trip.
	gs.protection = {"z01": 120}
	gs.since_defense = 42.5
	var file: Dictionary = JSON.parse_string(JSON.stringify(gs.to_save()))
	var b = load("res://scripts/game_state.gd").new()
	b.load_save(file)
	t._check(b.protection == {"z01": 120} and is_equal_approx(b.since_defense, 42.5), "protection and the calm after a defense save")
	b.load_save({"protection": {"z01": -4, "z02": "x"}, "since_defense": "soon"})
	t._check(b.protection == {"z01": 0} and b.since_defense == b.CALM_DEFAULT, "bad entries load as defaults")
	b.free()

	for id in pushes.points:
		if is_instance_valid(pushes.points[id]):
			pushes.points[id].free()
	pushes.free()
	turf.free()
	for k in saved:
		gs.set(k, saved[k])
	t._finished.append(GROUP)
