extends RefCounted
## Task 19: turf zones. Zones are built from the city blocks between the streets,
## each block in exactly one zone of 2 to 5 blocks, the same every time; zone_at finds
## each block's zone from its centre. Control: a corner guy down +15, a job +25, a
## business +40 (once) in a crew's zone, and a guy counts once however often he is
## downed; a business and a job, or two jobs, take a zone nobody holds (a business
## alone does not); at 100 the zone flips to the player with zone_taken rep and `flipped`. The
## bundled map gives the crew 3 or 4 zones away from the start. Turf saves and loads.

const GROUP := "turf"
const RoadGrid := preload("res://scripts/road_grid.gd")
const Zones := preload("res://scripts/world/zones.gd")
const Turf := preload("res://scripts/world/turf.gd")
const CrewCatalog := preload("res://scripts/catalog/crews.gd")

## Streets every 100 m, x and y from 0 to 500: twenty-five 88 m blocks inside the box.
static func _grid_roads() -> RoadGrid:
	var g := RoadGrid.new()
	for k in 6:
		var c := k * 100.0
		g.segs.append([Vector2(c, -50.0), Vector2(c, 550.0), 6.0])
		g.segs.append([Vector2(-50.0, c), Vector2(550.0, c), 6.0])
	g.segs.append([Vector2(50.0, 0.0), Vector2(50.0, 100.0), 2.5])  # an alley: it cuts no block
	g.build()
	return g

## Every block is in exactly one zone, zones hold 2 to 5 blocks, and each block's
## centre maps back to its zone.
static func _check_cover(t: SceneTree, z: Zones, label: String) -> void:
	var seen := {}
	var sizes_ok := true
	for zone in z.zones:
		if zone.blocks.size() < 2 or zone.blocks.size() > 5:
			sizes_ok = false
		for b in zone.blocks:
			seen[b] = seen.get(b, 0) + 1
	var once := seen.size() == z.blocks.size() and seen.values().all(func(n): return n == 1)
	t._check(once, "%s: every block is in exactly one zone (%d blocks, %d placed)" % [label, z.blocks.size(), seen.size()])
	t._check(sizes_ok, "%s: every zone holds 2 to 5 blocks" % label)
	var round_trip := true
	for zone in z.zones:
		for b in zone.blocks:
			if z.zone_at(z.blocks[b].center) != zone.id:
				round_trip = false
	t._check(round_trip, "%s: zone_at on each block's centre gives the block's zone" % label)
	var sym := true
	for zone in z.zones:
		for n in zone.neighbors:
			if not z.by_id(n).neighbors.has(zone.id):
				sym = false
	t._check(sym, "%s: neighbours go both ways" % label)

static func run(t: SceneTree) -> void:
	var gs: Node = t.root.get_node("GameState")
	var saved := {"turf": gs.turf.duplicate(true), "crews": gs.crews.duplicate(true), "rep": gs.rep}

	# A plain grid: 25 blocks, the alley cuts nothing, the roads belong to a zone.
	var z := Zones.new()
	z.build(_grid_roads(), Rect2(0, 0, 500, 500))
	t._check(z.blocks.size() == 25, "a 6 x 6 street grid has 25 blocks (%d)" % z.blocks.size())
	_check_cover(t, z, "grid")
	var mid := z.zone_at(Vector2(150, 150))
	t._check(mid != "" and z.zone_at(Vector2(150, 100)) != "", "a street point belongs to a zone too")
	t._check(z.zone_at(Vector2(-10, 50)) == "" and z.zone_at(Vector2(500, 50)) == "", "off the box is no zone")
	t._check(z.distance_to(mid, Vector2(150, 150)) == 0.0 and z.distance_to(mid, Vector2(150, 1200)) > 500.0,
		"distance to a zone is 0 inside it and grows outside")
	var again := Zones.new()
	again.build(_grid_roads(), Rect2(0, 0, 500, 500))
	t._check(again.zones.map(func(q): return [q.id, q.blocks]) == z.zones.map(func(q): return [q.id, q.blocks]),
		"building twice gives the same zones (no randomness)")

	# Control on the grid: one crew zone and the rest nobody's.
	gs.turf = {}
	gs.crews = {}
	gs.rep = 0
	var turf := Turf.new()
	t.root.add_child(turf)
	turf.setup(z, Vector2(50, 50))
	var crew_ids := turf.crew_zone_ids()
	t._check(crew_ids.size() >= 3 and crew_ids.size() <= 4, "the crew holds 3 or 4 zones (%s)" % [crew_ids])
	t._check(not crew_ids.has(z.zone_at(Vector2(50, 50))), "never the start's zone")
	var cz: String = crew_ids[0]
	t._check(turf.owner_of(cz) == "vesper" and turf.control(cz) == 0.0, "a crew zone starts the crew's, at 0")
	# One corner guy counts once: knocked out, up again, hit and knocked out again is still +15.
	var player := Node3D.new()
	player.add_to_group("player")
	t.root.add_child(player)
	var g = load("res://scripts/npc/crew_member.gd").new()
	g.setup("vesper", cz, {"melee": "", "gun": ""})
	g.turf = turf
	t.root.add_child(g)
	g.set_physics_process(false)
	g.target = player
	var Damage = load("res://scripts/combat/damage.gd")
	g.health.take(1000.0, Damage.MELEE, player)
	t._check(g.health.is_down() and turf.control(cz) == 15.0, "a corner guy down is +15 (%.0f)" % turf.control(cz))
	g._get_up()
	g.health.take(1.0, Damage.MELEE, player)
	t._check(g.holding(), "hit again after getting up, he is back in the fight")
	g.health.take(1000.0, Damage.MELEE, player)
	t._check(g.health.is_down() and turf.control(cz) == 15.0, "downing the same guy again adds nothing (%.0f)" % turf.control(cz))
	g.free()
	player.free()
	gs.crews = {}
	gs.turf[cz].control = 0.0
	var flips := []
	turf.flipped.connect(func(id, who): flips.append([id, who]))
	turf.corner_down(cz)
	t._check(turf.control(cz) == 15.0, "a corner guy down is +15 (%.0f)" % turf.control(cz))
	turf.credit(cz, &"job")
	t._check(turf.control(cz) == 40.0, "a job is +25 (%.0f)" % turf.control(cz))
	turf.credit(cz, &"business")
	t._check(turf.control(cz) == 80.0 and flips.is_empty(), "a business is +40, and 80 is not yet a flip")
	var rep0: int = gs.rep
	turf.corner_down(cz)
	t._check(turf.control(cz) == 95.0 and turf.owner_of(cz) == "vesper", "95 is still the crew's")
	turf.add_control(cz, 25.0, &"job")
	t._check(turf.owner_of(cz) == "player" and turf.control(cz) == 100.0, "at 100 the zone flips to the player")
	t._check(flips == [[cz, "player"]], "and `flipped` fires once with the zone and the player (%s)" % [flips])
	t._check(gs.rep == rep0 + int(gs.RepCatalog.GAINS[&"zone_taken"]), "taking a zone is worth the zone_taken rep")
	turf.corner_down(cz)
	turf.add_control(cz, 50.0, &"job")
	t._check(flips.size() == 1 and turf.owner_of(cz) == "player", "more control on your own zone flips nothing again")

	var neutral := ""
	for q in z.zones:
		if turf.owner_of(q.id) == "":
			neutral = q.id
			break
	t._check(neutral != "", "there is a zone nobody holds")
	turf.corner_down(neutral)
	t._check(turf.control(neutral) == 0.0, "a zone nobody holds has no corner guys to count")
	turf.credit(neutral, &"job")
	t._check(turf.owner_of(neutral) == "" and turf.control(neutral) == 50.0, "one job takes a neutral zone halfway")
	turf.credit(neutral, &"job")
	t._check(turf.owner_of(neutral) == "player", "two jobs take it")
	var other := ""
	for q in z.zones:
		if turf.owner_of(q.id) == "":
			other = q.id
			break
	turf.credit(other, &"business")
	t._check(other != "" and turf.owner_of(other) == "" and turf.control(other) == 50.0, "a business alone takes a neutral zone only halfway")
	turf.credit(other, &"job")
	t._check(turf.owner_of(other) == "player", "a business and a job there take it")

	# A business counts once, also across a save: the zone keeps its id in "biz".
	var third := ""
	for q in z.zones:
		if turf.owner_of(q.id) == "":
			third = q.id
			break
	var src := GDScript.new()
	src.source_code = "extends Node3D\nvar id := \"bodega\"\n"
	src.reload()
	var shop: Node3D = src.new()
	t.root.add_child(shop)
	shop.global_position = Vector3(z.by_id(third).center.x, 0, z.by_id(third).center.y)
	turf._credit_business(shop)
	turf._credit_business(shop)
	t._check(third != "" and turf.control(third) == 50.0, "the same business counts once (%.0f)" % turf.control(third))
	gs.turf = gs.saved_turf(JSON.parse_string(JSON.stringify(gs.turf)))
	var turf_b := Turf.new()
	t.root.add_child(turf_b)
	turf_b.setup(z, Vector2(50, 50))
	turf_b._credit_business(shop)
	t._check(turf_b.control(third) == 50.0 and turf_b.owner_of(third) == "", "a loaded run doesn't count it again, so no free flip (%.0f)" % turf_b.control(third))
	turf_b.free()
	# A second business in the same zone nobody holds adds nothing: it still needs a job.
	var src2 := GDScript.new()
	src2.source_code = "extends Node3D\nvar id := \"pizzeria\"\n"
	src2.reload()
	var shop2: Node3D = src2.new()
	t.root.add_child(shop2)
	shop2.global_position = shop.global_position + Vector3(5, 0, 5)
	turf._credit_business(shop2)
	t._check(turf.control(third) == 50.0 and turf.owner_of(third) == "", "two businesses in one neutral zone count 50 together, not a flip (%.0f)" % turf.control(third))
	t._check(gs.turf[third].biz.has("pizzeria"), "the second business is still remembered, so it never counts later")
	turf.credit(third, &"job")
	t._check(turf.owner_of(third) == "player", "a job there takes it")
	shop2.free()
	shop.free()

	t._check(Turf.guys_for("z00") >= 2 and Turf.guys_for("z01") <= 4 and Turf.guys_for("z02") >= 2
		and range(30).all(func(i): return Turf.guys_for("z%02d" % i) >= 2 and Turf.guys_for("z%02d" % i) <= 4),
		"a crew zone has 2 to 4 corner guys")
	t._check(not Turf.hostile_rule("vesper", cz, cz), "rep 0 and unprovoked: the crew leaves you be, even on its corner")
	gs.rep = gs.RepCatalog.LEVELS[2]
	t._check(Turf.hostile_rule("vesper", cz, cz) and not Turf.hostile_rule("vesper", cz, neutral),
		"at the crew's rep the guys come for you on their corner only")
	gs.rep = 0
	CrewCatalog.provoke("vesper")
	t._check(Turf.hostile_rule("vesper", cz, neutral), "provoked, they come for you anywhere")

	# Save round trip: owners, control and the crew's standing.
	var file: Dictionary = JSON.parse_string(JSON.stringify(gs.to_save()))
	var b = load("res://scripts/game_state.gd").new()
	b.load_save(file)
	t._check(b.turf.get(cz, {}).get("owner") == "player" and b.turf[cz].control == 100.0, "a taken zone stays taken after a save")
	t._check(b.turf.get(crew_ids[1], {}).get("owner") == "vesper", "a crew zone stays the crew's")
	t._check(b.turf.get(neutral, {}).get("owner") == "player" and b.crews == {"vesper": {"hostile": true}},
		"the crew's provocation saves too")
	b.free()
	turf.free()

	# The bundled map: real blocks, and the crew's turf far from the start.
	var CityBuilder = load("res://scripts/city_builder.gd")
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/les.json"))
	var cb = CityBuilder.new()
	var city := Node3D.new()
	cb.build(data, city)
	var real := Zones.new()
	var t0 := Time.get_ticks_msec()
	real.build(cb.roads, cb.m1_box())
	var ms := Time.get_ticks_msec() - t0
	t._check(real.blocks.size() >= 40 and real.zones.size() >= 12, "the map has %d blocks in %d zones" % [real.blocks.size(), real.zones.size()])
	t._check(ms < 600, "building the zones takes under 0.6 s (%d ms)" % ms)
	_check_cover(t, real, "map")
	# The crew's turf goes by the baked zones, the ones the game plays on: trimmed streets (#100)
	# cut the bundled map a little differently.
	real = Zones.new()
	real.load_baked(load("res://scripts/world/world_data.gd").zones_data())
	var anchor: Vector2 = cb.start_anchor()
	var crews := Turf.crew_zones(real, anchor)
	var home := String(CrewCatalog.ALL[0].home_zone)
	t._check(crews.size() >= 3 and crews.size() <= 4 and crews.has(home), "the crew holds 3 or 4 map zones from its home %s (%s)" % [home, crews.keys()])
	var near := 1e9
	for id in crews:
		near = minf(near, real.distance_to(id, anchor))
	t._check(near > 200.0, "the crew's turf starts over 200 m from the start (%.0f m)" % near)
	city.free()

	gs.turf = saved.turf
	gs.crews = saved.crews
	gs.rep = saved.rep
	t._finished.append(GROUP)
