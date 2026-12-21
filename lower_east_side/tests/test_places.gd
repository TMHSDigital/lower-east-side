extends RefCounted
## Every place from its own generator on a fixed world (#77): a place's generator is
## the same on every launch and differs from every other place's, the catalog covers
## the start and every business, and the waypoint copes with a business left off the map.

const GROUP := "places"

static func run(t: SceneTree) -> void:
	var World = load("res://scripts/world/world.gd")
	var PlaceCatalog = load("res://scripts/catalog/places.gd")
	var BusinessCatalog = load("res://scripts/catalog/businesses.gd")
	var W = load("res://scripts/waypoint.gd")
	var gs: Node = t.root.get_node("GameState")

	var a: int = World.rng_for("bodega").randi()
	var b: int = World.rng_for("bodega").randi()
	t._check(a == b, "a place's generator is the same every launch")
	t._check(World.rng_for("bodega").randi() != World.rng_for("fence").randi(), "places have their own generators")
	# world.gd's own FNV-1a hash, not the engine's, so every Godot version builds the same map.
	# Expected values from an independent Python implementation and the published test vector.
	t._check(World.fnv1a_32("a".to_utf8_buffer()) == 0xe40c292c, "FNV-1a matches its published test vector for \"a\"")
	t._check(World.fnv1a_32("1:bodega".to_utf8_buffer()) == 3291383682, "FNV-1a of \"1:bodega\" is 3291383682")
	t._check(World.fnv1a_32("1:fence".to_utf8_buffer()) == 2376234995, "FNV-1a of \"1:fence\" is 2376234995")
	t._check(World.fnv1a_32(PackedByteArray()) == 0x811c9dc5, "FNV-1a of nothing is its offset basis")
	t._check(World.rng_for("car_0").randi() != World.rng_for("car_1").randi(), "each parked car has its own generator")
	t._check(World.rng_for("tags").randi() == World.rng_for("tags").randi(), "the tag gates come from the fixed world too")

	var ids: Array = PlaceCatalog.ALL.map(func(p): return p.id)
	t._check(ids.has("start"), "the player start is a place")
	t._check(ids[0] == "start", "the start is placed first, since every distance is measured from it")
	var unique := {}
	for id in ids:
		unique[id] = true
	t._check(unique.size() == ids.size(), "place ids are unique")
	var fields_ok := true
	for p in PlaceCatalog.ALL:
		fields_ok = fields_ok and p.has_all(["id", "kind", "min_d", "max_d", "spacing", "gap", "min_free"]) \
			and p.kind in ["business", "hustle", "contact", "start", "cars", "safe", "garage", "parking"] and p.min_d <= p.max_d
	t._check(fields_ok, "every place has its kind and pick arguments")
	t._check(BusinessCatalog.ids().all(func(id): return PlaceCatalog.by_id(id).get("kind") == "business"),
		"every business in the catalog has a place on the map")
	t._check(PlaceCatalog.ALL.filter(func(p): return p.kind == "business").all(func(p): return not BusinessCatalog.by_id(p.id).is_empty()),
		"every business place has a business in the catalog")
	t._check(PlaceCatalog.by_id("cars").get("count", 0) == 10 and PlaceCatalog.car_id(3) == "car_3", "ten parked cars, each its own place")
	t._check(PlaceCatalog.by_id("nope").is_empty(), "an unknown place id finds nothing")

	# A business that found no spot is never pointed to, but still holds its place in the order.
	var gone := {"id": "laundromat", "owned": false, "price": 1500, "register": 0, "placed": false}
	var bodega := {"id": "bodega", "owned": true, "price": 600, "register": 0}
	var pizza := {"id": "pizzeria", "owned": false, "price": 2500, "register": 0}
	t._check(W.choose("", 5000, [bodega, gone, pizza]) == "", "an unplaced business is not pointed to, and the next one still waits for it")
	var gone_owned: Dictionary = gone.merged({"owned": true}, true)
	t._check(W.choose("", 5000, [bodega, gone_owned, pizza]) == "pizzeria", "an owned but unplaced business unlocks the next one")
	t._check(W.choose("", 0, [bodega.merged({"register": 300}, true), gone, pizza]) == "bodega", "the businesses before it work as usual")

	# A business given an unknown id is left clearly invalid, and owning it records nothing.
	var biz = load("res://scripts/business.gd").new()
	biz.configure("bodega")
	t._check(biz.is_valid() and biz.id == "bodega", "a known id configures the business")
	var bad = load("res://scripts/business.gd").new()
	bad.configure("no_such_shop")
	t._check(not bad.is_valid() and bad.id == "", "an unknown id leaves the business invalid")
	biz.free()
	bad.free()
	var saved_owned: Dictionary = gs.owned.duplicate()
	gs.owned = {}
	gs.add_business("")
	t._check(gs.owned.is_empty(), "owning a business with no id records nothing")
	gs.owned = saved_owned
	t._finished.append(GROUP)
