extends RefCounted
## The bigger map (M1): the bundled OSM export covers about twice the first map's
## area, east past Clinton St and south to Grand St, so a rival crew's turf and a car
## chase fit. It must still build fast, and the player must still start on the first,
## busy blocks around Delancey, Rivington and Orchard. (That every catalog place
## still finds a spot needs physics; the autotest checks it with "<id> was placed".)

const GROUP := "map_m1"

## The first map's box, to measure the growth against.
const FIRST_BBOX := {"south": 40.7175, "west": -73.9925, "north": 40.7225, "east": -73.9850}

static func run(t: SceneTree) -> void:
	var CityBuilder = load("res://scripts/city_builder.gd")
	var PlaceCatalog = load("res://scripts/catalog/places.gd")
	var bb: Dictionary = CityBuilder.BBOX
	var area: float = (bb.north - bb.south) * (bb.east - bb.west)
	var first: float = (FIRST_BBOX.north - FIRST_BBOX.south) * (FIRST_BBOX.east - FIRST_BBOX.west)
	t._check(area >= first * 1.5 and area <= first * 2.1, "the map is 1.5 to 2 times the first map's area (%.2fx)" % (area / first))
	t._check(bb.south < FIRST_BBOX.south and bb.east > FIRST_BBOX.east, "it grows south toward Grand St and east toward the river")
	var sa: Dictionary = CityBuilder.START_AT
	t._check(sa.lat > FIRST_BBOX.south and sa.lat < FIRST_BBOX.north and sa.lon > FIRST_BBOX.west and sa.lon < FIRST_BBOX.east,
		"the start anchor is on the first map's blocks")

	var t0 := Time.get_ticks_msec()
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://data/les.json"))
	var cb = CityBuilder.new()
	var city := Node3D.new()
	cb.build(data, city)
	var ms := Time.get_ticks_msec() - t0
	t._check(cb.stats.buildings > 900, "the bundled map builds over 900 buildings (got %d)" % cb.stats.buildings)
	t._check(ms < 3000, "parsing and building the map takes under 3 s (%d ms)" % ms)
	var size: Vector2 = cb.bmax - cb.bmin
	t._check(size.x > 850.0 and size.y > 780.0, "the buildings span the whole box (%.0f x %.0f m)" % [size.x, size.y])

	var names := {}
	for s in cb.sign_spots:
		names[s.name] = true
	var wanted := ["Delancey Street", "Rivington Street", "Orchard Street", "Essex Street", "Grand Street", "Clinton Street"]
	var missing := wanted.filter(func(n): return not names.has(n))
	t._check(missing.is_empty(), "the first blocks' streets and the new ones are on the map (missing %s)" % [missing])

	var anchor: Vector2 = cb.start_anchor()
	var max_d: float = PlaceCatalog.by_id("start").max_d
	var near: Array = cb.spawn_candidates.filter(func(p): return p.distance_to(anchor) < max_d)
	t._check(near.size() >= 10, "there are start spots near the anchor (%d)" % near.size())
	t._check(anchor.length() > 50.0, "the anchor is off the bigger map's middle, so the start is not just the origin")
	city.free()
	t._finished.append(GROUP)
