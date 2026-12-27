extends RefCounted
## The regulars on the stoops: who is out when, what they say and how long until they say it
## again, getting out of the way, running and coming back, and Mrs. Baptiste's coffee.

const GROUP := "regulars"
const Street := preload("res://scripts/world/regulars.gd")
const Catalog := preload("res://scripts/catalog/regulars.gd")
const Talk := preload("res://scripts/catalog/street_talk.gd")
const Regular := preload("res://scripts/regular.gd")
const Stoop := preload("res://scripts/world/stoop.gd")
const Crowd := preload("res://scripts/crowd.gd")
const Ped := preload("res://scripts/pedestrian.gd")
const CoffeeBox := preload("res://scripts/coffee_box.gd")
const Damage := preload("res://scripts/combat/damage.gd")
const DT := 1.0 / 60.0

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := [gs.cash, gs.heat, gs.rep, gs.coffee, gs.tip_until, gs.elapsed, gs.cash]
	gs.heat = 0.0
	_catalog(t)
	_lines(t)
	_words(t)
	await _people(t, gs)
	_coffee_saved(t, gs)
	for k in ["cash", "heat", "rep", "coffee", "tip_until", "elapsed", "cash"]:
		gs.set(k, saved.pop_front())
	t._finished.append(GROUP)

static func _catalog(t: SceneTree) -> void:
	var others := Crowd.everybody()
	var who := Catalog.everybody()
	t._check(who.size() >= 20 and who.all(func(w): return not others.has(w)), "%d regulars, none of whom walks past themselves" % who.size())
	t._check(who.all(func(w): return ResourceLoader.exists(Crowd.DIR + w + ".glb") and Catalog.TALL.has(w)), "each has a body and a height")
	t._check(Catalog.GROUPS.all(func(g): return g.people.size() >= 2 and g.people.size() <= 5), "two to five to a group")
	var before := 4.9
	var steady := true
	for i in 100:
		var h := Catalog.clock(480.0 * (0.875 + i / 100.0))
		steady = steady and h > before
		before = h
	t._check(steady and before < 29.0, "the clock goes from five to five")
	t._check(is_equal_approx(Catalog.clock(0.0), 7.0) and is_equal_approx(Catalog.clock(240.0), 19.0), "a run starts at seven, and dusk is at seven")
	var out := func(h: float) -> int:
		var n := 0
		for g in Catalog.GROUPS:
			n += g.people.filter(func(p): return Catalog.out_at(p, h)).size()
		return n
	t._check(out.call(19.0) > out.call(9.0) and out.call(9.0) > out.call(26.5) and out.call(26.5) >= 2, "most are out in the evening, a few at half past two (%d, %d, %d)" % [out.call(19.0), out.call(9.0), out.call(26.5)])
	t._check(Catalog.out_at({"from": 16.0, "to": 28.5}, 2.0) and not Catalog.out_at({"from": 16.0, "to": 28.5}, 5.0), "hours go on over midnight")

static func _lines(t: SceneTree) -> void:
	var all := Talk.all()
	var seen := {}
	for l in all:
		seen[Talk.text_of(l)] = true
	t._check(all.size() >= 250 and seen.size() == all.size(), "%d lines, no two the same" % all.size())
	t._check(all.all(func(l): return Talk.text_of(l).length() > 5 and Talk.text_of(l).length() <= 120), "each short enough to read in passing")
	t._check(Catalog.everybody().all(func(w): return Talk.OWN.get(w, []).size() >= 5), "everybody has something of their own to say")
	var talks_ok := Talk.BETWEEN.all(func(talk):
		return Catalog.GROUPS.any(func(g):
			var here: Array = g.people.map(func(p): return p.who)
			for i in range(0, talk.size(), 2):
				if not here.has(talk[i]):
					return false
			return talk.size() >= 4))
	t._check(talks_ok, "those who talk to each other sit together")
	t._check(Talk.text_of({"text": "Hola.", "lang": "es", "gloss": "Hello."}) == "Hola.\n(Hello.)", "a line in another language can bring its meaning along")

static func _words(t: SceneTree) -> void:
	var me := Vector2.ZERO
	t._check(Street.word_for(Vector2(200, 10), me, "Ludlow Street") == "The car's on Ludlow Street, 2 blocks east of here.", "two blocks east")
	t._check(Street.word_for(Vector2(0, -90), me, "") == "The car's out there, a block uptown of here.", "a block uptown")
	t._check(Street.word_for(Vector2(5, 20), me, "Allen Street").contains("right here"), "right here")
	var ends := [{"name": "A", "p": Vector2(0, 0), "dir": Vector2(0, -1)}, {"name": "B", "p": Vector2(50, 0), "dir": Vector2(0, -1)}]
	t._check(Street.street_at(ends, Vector2(51, 80)) == "B" and Street.street_at(ends, Vector2(25, 80)) == "", "the street a car is on")

static func _player(t: SceneTree, at: Vector3) -> Node3D:
	var p: Node3D = load("res://scripts/player.gd").new()
	t.root.add_child(p)
	p.set_physics_process(false)
	p.set_process(false)
	p.global_position = at
	return p

static func _people(t: SceneTree, gs: Node) -> void:
	var def: Dictionary = Catalog.GROUPS[0].duplicate(true)
	def.at = Vector2(8100, 0)
	def.n = Vector2(0, 1)
	var p := _player(t, Vector3(8100, 0, 40))
	var street := Street.new()
	t.root.add_child(street)
	street.set_process(false)
	street.player = p
	var g := Street.frame(def)
	g.node = Node3D.new()
	street.add_child(g.node)
	street.groups = [g]
	for one in def.people:
		street._put_out(g, one)
	await t.process_frame
	var adele: Node3D = g.people[Catalog.ADELE]
	var kid: Node3D = g.people["Male_Adult_06"]
	t._check(adele.seated() and is_equal_approx(adele.position.y, Stoop.RISE) and not adele.is_in_group("pedestrians") and adele.pickpocket == null,
		"Mrs. Baptiste sits on the third step from the top, and nobody lifts her purse")
	t._check(def.people.all(func(one): return one.seat != "step" or (one.k >= 2 and one.k < Stoop.STEPS)), "nobody sits in the doorway")

	# The player is suddenly far off (a jump, a bust), and suddenly back.
	var cam := Camera3D.new()
	t.root.add_child(cam)
	cam.current = true
	gs.elapsed = 170.0
	g.met = true
	cam.global_position = Vector3(8100, 2, 400)
	street._look = 0.0
	street._process(0.01)
	t._check(g.people.is_empty(), "nobody sits there while the player is far away")
	cam.global_position = Vector3(8100, 2, 12)
	for i in 400:
		street._look = 0.0
		street._process(0.01)
		await t.process_frame
		if g.people.size() == def.people.filter(func(q): return Catalog.out_at(q, Catalog.clock(170.0))).size():
			break
		OS.delay_msec(5)
	t._check(g.people.size() == 3, "and they are there when the player is back, in full view or not (%d)" % g.people.size())
	cam.queue_free()
	for one in def.people:
		if not g.people.has(one.who):
			street._put_out(g, one)
	adele = g.people[Catalog.ADELE]
	kid = g.people["Male_Adult_06"]

	# Someone who stands makes room, and goes back.
	p.global_position = kid.global_position + Vector3(0.1, 0, 0.35)
	for i in 90:
		kid._physics_process(DT)
	var d: float = Vector2(kid.position.x - p.global_position.x, kid.position.z - p.global_position.z).length()
	t._check(d > 0.75 and kid.position.z <= 0.0 + kid.spot.z + 0.01, "someone in the player's way steps aside, not out into the sidewalk (%.2f m)" % d)
	p.global_position = Vector3(8100, 0, 40)
	for i in 120:
		kid._physics_process(DT)
	t._check(kid.position.distance_to(g.origin + Vector3(kid.spot.x, 0, kid.spot.z)) < 0.02, "and is back in place when they are gone")

	# Shots: up, off the steps and away, then back when it is quiet.
	var at := adele.position
	street.trouble(adele.global_position + Vector3(2, 0, 3), 40.0)
	t._check(g.people.values().all(func(r): return r.fleeing()), "shots get everybody up")
	for i in 60 * 4:
		adele._physics_process(DT)
	t._check(adele.position.y < 0.01 and adele.position.distance_to(at) > 6.0, "off the steps and down the sidewalk (%.1f m)" % adele.position.distance_to(at))
	var secs := 0.0
	while not adele.in_place() and secs < 90.0:
		adele._physics_process(DT)
		secs += DT
	adele._physics_process(DT)
	t._check(adele.in_place() and adele.position.distance_to(at) < 0.01 and secs > 15.0, "and back on the same step after %.0f s" % secs)
	for r in g.people.values():
		while not r.in_place():
			r._physics_process(DT)
	street.trouble(g.origin + Vector3(0, 0, 9), 5.0)
	t._check(adele.in_place(), "a fight across the street is worth staying for")

	# Who hurts one of them pays as for a walker, and the block remembers.
	gs.rep = 50
	var leonard: Node3D = g.people["Business_Male_07"]
	leonard.health.take(leonard.health.max_hp, Damage.MELEE, p)
	t._check(leonard.is_down() and gs.heat > 0.0 and gs.rep < 50, "hitting a neighbor costs heat and rep")
	for i in 60:
		leonard._physics_process(DT)
	t._check(leonard.position.y < 0.01 and leonard.position.z >= g.front, "and they don't lie in the air over the steps")
	t._check(street.going_on(g) == ["cold"], "the block has nothing nice to say after that")
	g.hit = -INF
	gs.heat = 0.0

	# Two hours of remarks.
	for r in g.people.values():
		r._flee = 0.0
		r.state = Regular.IN_PLACE
	gs.elapsed = 100.0
	var last := {}
	var soonest := INF
	var n := 0
	for i in 400:
		street._now += street.PAUSE[0]
		street._queue.clear()
		if street.remark(g):
			n += 1
			var key: String = street._bubble.text
			soonest = minf(soonest, street._now - last.get(key, -INF))
			last[key] = street._now
	t._check(n > 60 and soonest > 420.0, "%d remarks at the quickest pace, the same one after %.0f s at the soonest" % [n, soonest])
	street._hush()

	# The coffee.
	gs.cash = 1
	gs.coffee = false
	var box := CoffeeBox.new()
	t.root.add_child(box)
	box.use(p)
	t._check(gs.coffee and gs.cash == 0, "a coffee is a dollar")
	box.use(p)
	t._check(gs.cash == 0 and not box.prompt(p).contains("Take"), "one at a time")
	street.greet(adele)
	t._check(not gs.coffee and adele.cup.visible and gs.tip_until > gs.elapsed + 60.0, "she takes it, and tells where the police are")
	var until: float = gs.tip_until
	gs.tip_until = -1.0
	street._sip = 0.0
	street.greet(adele)
	t._check(gs.tip_until < 0.0 and until > 0.0, "without one she only says what she would like")

	# Walkers go round.
	Ped.groups = [Street.bend(g)]
	var line: float = g.walk - Ped.CURB
	var beside := Ped.round_groups(Street.spot(g, 0.0, line))
	t._check(line + beside.y >= g.front + 0.45 and line + beside.y < g.walk - 0.3, "walkers go round the steps and stay on the sidewalk")
	t._check(Ped.round_groups(Street.spot(g, 7.0, line)) == Vector2.ZERO, "and walk straight on elsewhere")
	Ped.groups = []

	# And round a post on their line, on the side where there is no wall.
	var way := {"pts": [Vector2(7000, 0), Vector2(7040, 0)], "w": 10.0}
	var post := Ped.sidewalk_point(way.pts[0], way.pts[1], 0.5, 5.0, 1.0)
	var wall := func(q: Vector2) -> bool: return absf(q.y) < absf(post.y) + 0.2
	Ped.note_posts([[post, 0.1], [post + Vector2(10, 3), 0.1]], [way], wall)
	var least := INF
	var jump := 0.0
	var was := Vector2.ZERO
	for i in 200:
		var q := Vector2(7010 + i * 0.1, post.y)
		var off := Ped.round_groups(q)
		least = minf(least, (q + off).distance_to(post))
		jump = maxf(jump, off.distance_to(was)) if i else 0.0
		was = off
	t._check(least >= Ped.BODY + 0.1 and wall.call(post + Ped.round_groups(post)), "walkers go round a post, away from the wall (%.2f m)" % least)
	t._check(jump < 0.06 and Ped.round_groups(post + Vector2(9, 0)) == Vector2.ZERO, "smoothly, and straight on elsewhere (%.2f m)" % jump)
	Ped.posts = {}
	for n2 in [box, street, p]:
		n2.queue_free()
	await t.process_frame

static func _coffee_saved(t: SceneTree, gs: Node) -> void:
	gs.coffee = true
	var d: Dictionary = gs.to_save()
	t._check(d.coffee == true, "the coffee is saved")
	d.erase("coffee")
	t._check(not (typeof(d.get("coffee")) == TYPE_BOOL and d.get("coffee")), "a save from before has none")
	gs.coffee = false
