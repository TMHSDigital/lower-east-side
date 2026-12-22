extends RefCounted
## The baked layout (data/places.json and data/zones.json): every place, tag gate and turf
## border is where M1 put it, whatever map the game builds from. The M1 streets the zones
## were cut from are in tests/fixtures/streets_m1.json, so these checks hold when the
## bundled map changes. Also: a missing or damaged file is an empty answer (the game then
## draws the layout live), and baking only ever adds.

const GROUP := "world_data"
const WorldData := preload("res://scripts/world/world_data.gd")
const Zones := preload("res://scripts/world/zones.gd")
const Bake := preload("res://scripts/debug/bake.gd")
const CityBuilder := preload("res://scripts/city_builder.gd")
const RoadGrid := preload("res://scripts/road_grid.gd")
const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const STREETS := "res://tests/fixtures/streets_m1.json"
const M1_SAVE := "res://tests/fixtures/save_v2_m1.json"
## The M1 box, as M1's city_builder.gd had it.
const M1_BBOX := {"south": 40.7155, "west": -73.9925, "north": 40.7225, "east": -73.9820}
const DIR := "user://_test_world_data"

static func run(t: SceneTree) -> void:
	WorldData.forget()
	print("test_world_data: warnings and errors that name %s are expected (missing and damaged files, read on purpose)" % DIR)
	_origin(t)
	_places(t)
	_zones(t)
	_m1_save(t)
	_bad_files(t)
	_baking(t)
	_bake_run(t)
	t._finished.append(GROUP)

static func _origin(t: SceneTree) -> void:
	var cb := CityBuilder.new()
	t._check(cb.to_local_xz(40.7190, -73.98725).length() < 0.01, "the origin is the M1 box centre")
	# M1 measured from the middle of its box, with the metres per degree taken there.
	var lat0: float = (M1_BBOX.south + M1_BBOX.north) * 0.5
	var lon0: float = (M1_BBOX.west + M1_BBOX.east) * 0.5
	var m_per_lon := 111320.0 * cos(deg_to_rad(lat0))
	var off := 0.0
	for lat in [M1_BBOX.south, 40.72, M1_BBOX.north]:
		for lon in [M1_BBOX.west, -73.98875, M1_BBOX.east]:
			var m1 := Vector2((lon - lon0) * m_per_lon, -(lat - lat0) * 110540.0)
			off = maxf(off, cb.to_local_xz(lat, lon).distance_to(m1))
	t._check(off < 0.01, "every corner of the M1 map is within 1 cm of where M1 had it (%.4f m)" % off)

static func _places(t: SceneTree) -> void:
	t._check(WorldData.place("bodega").get("xz", Vector2.INF).distance_to(Vector2(-187, -148)) < 1.0, "the bodega is where M1 put it")
	t._check(WorldData.place("order_car").get("xz", Vector2.INF).distance_to(Vector2(-80, -163)) < 1.0, "so is the last M1 place")
	t._check(WorldData.place("nope").is_empty(), "a place that isn't baked is an empty answer")
	var ids := PlaceCatalog.ids()
	t._check(ids.size() == PlaceCatalog.ALL.size() + 9 and ids.has("car_0") and ids.has("car_9") and not ids.has("cars"),
		"the catalog's ids name each parked car (%d)" % ids.size())
	var missing := ids.filter(func(id): return WorldData.place(id).is_empty())
	t._check(missing.is_empty(), "every catalog place is baked (missing %s; run tools/test.ps1 -BakeWorld)" % [missing])
	# What each kind needs to stand the right way round.
	var turned := []
	for id in ids:
		var needs := "dir" if PlaceCatalog.has_dir(id) else "to_street"
		if absf(WorldData.place(id).get(needs, Vector2.ZERO).length() - 1.0) > 0.001:
			turned.append(id)
	t._check(turned.is_empty(), "every baked place says which way it faces (not %s)" % [turned])
	# The way the M1 build turned them (rotation.y, from its own log).
	var car: Vector2 = WorldData.place("car_0").get("dir", Vector2.ZERO)
	t._check(absf(angle_difference(-atan2(car.y, car.x) + PI / 2, 4.334445)) < 0.0001, "the first parked car faces as in M1")
	var door: Vector2 = WorldData.place("bodega").get("to_street", Vector2.ZERO)
	t._check(absf(angle_difference(atan2(door.x, door.y), 2.763649)) < 0.0001, "and so does the bodega")
	var gates := WorldData.tag_gates()
	t._check(gates.size() == 10, "ten tag gates")
	t._check(gates.all(func(g): return absf(g.n.length() - 1.0) < 0.001 and g.w >= 9.0), "each gate has its wall's normal and its street's width")

static func _zones(t: SceneTree) -> void:
	var src: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STREETS))
	var grid := RoadGrid.new()
	for s in src.segs:
		grid.segs.append([Vector2(s[0], s[1]), Vector2(s[2], s[3]), float(s[4])])
	var box := Rect2(src.box[0], src.box[1], src.box[2], src.box[3])
	var z := Zones.new()
	z.load_baked(WorldData.zones_data())
	var live := Zones.new()
	live.build(grid, box)
	t._check(live.zones.size() == 24 and live.zones[0].id == "z00" and live.zones[23].id == "z23", "M1's streets cut into z00 to z23")
	t._check(z.zones.map(func(q): return q.id) == live.zones.map(func(q): return q.id), "the same 24 ids")
	# 2,000 fixed points over the M1 box.
	var points := []
	for i in 50:
		for j in 40:
			points.append(box.position + box.size * Vector2((i + 0.5) / 50.0, (j + 0.5) / 40.0))
	t._check(points.all(func(p): return z.zone_at(p) != "" and z.zone_at(p) == live.zone_at(p)), "baked borders equal M1's")
	t._check(z._label == live._label, "down to the last 5 m cell")
	t._check(z.zone_at(box.position - Vector2.ONE) == "" and z.zone_at(box.end + Vector2(10, 10)) == "", "off the baked ground is no zone")
	_check_same(t, z, live, "the baked zones")

	t._check(Zones.new().load_baked(z.to_baked()).size() == z.zones.size(), "bake and load round trip")
	var again := Zones.new()
	again.load_baked(JSON.parse_string(Bake.to_text(live.to_baked())))
	_check_same(t, again, live, "freshly baked zones")

## Everything turf, the maps and the pushes read from a zone, besides the borders.
static func _check_same(t: SceneTree, a: Zones, b: Zones, what: String) -> void:
	var same := a.zones.size() == b.zones.size() and a.blocks.size() == b.blocks.size()
	if same:
		for i in a.zones.size():
			var p: Dictionary = a.zones[i]
			var q: Dictionary = b.zones[i]
			same = same and p.id == q.id and p.blocks == q.blocks and p.neighbors == q.neighbors \
				and p.center.distance_to(q.center) < 0.01 and _same_poly(p.poly, q.poly) and a.by_id(p.id) == p
		for i in a.blocks.size():
			var p: Dictionary = a.blocks[i]
			var q: Dictionary = b.blocks[i]
			same = same and p.zone == q.zone and p.cells == q.cells and p.center.distance_to(q.center) < 0.01 and _same_poly(p.poly, q.poly)
	t._check(same, "%s have the same blocks, neighbours, centres and outlines" % what)

static func _same_poly(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if a[i].distance_to(b[i]) > 0.01:
			return false
	return true

## A run saved by the M1 build still finds its zones and its tag.
static func _m1_save(t: SceneTree) -> void:
	var save: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(M1_SAVE))
	var z := Zones.new()
	z.load_baked(WorldData.zones_data())
	t._check(save.turf.keys().all(func(id): return not z.by_id(id).is_empty()), "every zone in an M1 save is a baked zone")
	var tag := Vector2(save.tags[0][0], save.tags[0][1])
	t._check(WorldData.tag_gates().any(func(g): return g.stand.distance_to(tag) < 0.01), "an M1 save's tag is on a baked gate")

## Missing and damaged files: empty answers, never an error.
static func _bad_files(t: SceneTree) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var path := DIR + "/bad.json"
	var keep := [WorldData.places_path, WorldData.zones_path]
	WorldData.places_path = DIR + "/none.json"
	WorldData.zones_path = DIR + "/none.json"
	WorldData.forget()
	t._check(WorldData.place("bodega").is_empty() and WorldData.tag_gates().is_empty() and WorldData.zones_data().is_empty(),
		"without the files nothing is baked")
	WorldData.places_path = path
	WorldData.zones_path = path
	for text in ["", "{\"places\": {", "[1, 2]", "{}", "{\"places\": 5, \"tag_gates\": 5}"]:
		_write(path, text)
		WorldData.forget()
		t._check(WorldData.place("bodega").is_empty() and WorldData.tag_gates().is_empty()
			and Zones.new().load_baked(WorldData.zones_data()).is_empty(), "a damaged file bakes nothing (%s)" % text)
	# One bad entry leaves the good ones; a bad gate leaves no gates, since a save names them by place.
	_write(path, "{\"places\": {\"a\": {\"xz\": [1, 2]}, \"b\": {\"xz\": [1]}, \"c\": 3, \"d\": {\"xz\": [1, \"2\"]}, \"e\": {\"xz\": [1, 2], \"dir\": 4}},"
		+ " \"tag_gates\": [{\"stand\": [1, 2], \"n\": [0, 1], \"w\": 16}, {\"stand\": [1, 2]}]}")
	WorldData.forget()
	t._check(WorldData.place("a") == {"xz": Vector2(1, 2), "to_street": Vector2.ZERO, "dir": Vector2.ZERO}, "a good entry next to bad ones still reads")
	t._check(["b", "c", "d", "e"].all(func(id): return WorldData.place(id).is_empty()), "the bad ones are empty")
	t._check(WorldData.tag_gates().is_empty(), "one bad gate and none are used")
	WorldData.places_path = keep[0]
	WorldData.zones_path = keep[1]
	WorldData.forget()

	var good := WorldData.zones_data()
	var wrecks := {
		"no cells": func(d): d.erase("rows"),
		"a short row": func(d): d.rows[3] = [0, 4],
		"a row missing": func(d): d.rows.pop_back(),
		"an unknown block": func(d): d.rows[0][0] = 999,
		"a block in no zone": func(d): d.zones[0].blocks.pop_back(),
		"a block in two zones": func(d): d.zones[0].blocks.append(d.zones[1].blocks[0]),
		"the same id twice": func(d): d.zones[1].id = d.zones[0].id,
		"a block without an outline": func(d): d.blocks[2].poly = [],
		"another cell size": func(d): d.cell = 4,
		"a broken box": func(d): d.box = [0, 0, "x", 1],
	}
	for what in wrecks:
		var d: Dictionary = good.duplicate(true)
		wrecks[what].call(d)
		var z := Zones.new()
		t._check(z.load_baked(d).is_empty() and z.zone_at(Vector2.ZERO) == "", "zones with %s don't load" % what)

static func _baking(t: SceneTree) -> void:
	# 1/1024 and 3/1024 are exactly halfway at the ninth decimal; each system rounds those its own way.
	t._check([0.0009765625, 0.0029296875, -0.0009765625, 10.0, -0.0, 3, 0.1].map(Bake._number)
		== ["0.000976563", "0.002929688", "-0.000976563", "10", "0", "3", "0.1"], "numbers are written the same on every system")
	# The checked-in files are exactly what the bake writes, so a second bake can't churn them.
	for path in [WorldData.places_path, WorldData.zones_path]:
		var text := FileAccess.get_file_as_string(path)
		t._check(text != "" and Bake.to_text(JSON.parse_string(text)) == text, "%s is as the bake writes it" % path.get_file())
	var old := {"places": {"a": {"xz": [1.0, 2.0]}}, "tag_gates": []}
	var spots := {"a": {"xz": Vector2(9, 9), "to_street": Vector2.ZERO, "dir": Vector2.ZERO},
		"b": {"xz": Vector2(0.1, -300.7), "to_street": Vector2(0, 1), "dir": Vector2.ZERO}}
	var gates := [{"stand": Vector2(5, 6), "n": Vector2(1, 0), "w": 12.0}]
	var added := Bake.add_places(old, spots, gates)
	t._check(added.places.a == {"xz": [1.0, 2.0]}, "baking never moves a place already there")
	t._check(added.places.keys() == ["a", "b"] and added.tag_gates.size() == 1, "it adds the missing place and gates")
	t._check(old.places.size() == 1, "and leaves what it was given alone")
	var text := Bake.to_text(added)
	t._check(Bake.to_text(Bake.add_places(JSON.parse_string(text), spots, [])) == text, "baking again writes the same bytes")
	t._check("\t\t\"b\": {\"xz\": [0.1" in text and text.ends_with("}\n") and not "\r" in text, "one place a line, for a readable diff")
	# Written out and read back, a spot is the same number, not just a near one.
	DirAccess.make_dir_recursive_absolute(DIR)
	_write(DIR + "/baked.json", text)
	var keep := WorldData.places_path
	WorldData.places_path = DIR + "/baked.json"
	WorldData.forget()
	t._check(WorldData.place("b") == spots.b and WorldData.tag_gates() == gates, "what was baked reads back the same")
	WorldData.places_path = keep
	WorldData.forget()

	# A file that is there but can't be read is never baked over: its places would move.
	t._check(Bake.refusal(DIR + "/none.json", {}) == "", "a missing file can be baked")
	_write(DIR + "/bad.json", "{\"places\": {")
	t._check(Bake.refusal(DIR + "/bad.json", {}) != "", "a damaged one can't")
	t._check(Bake.refusal(DIR + "/baked.json", {"--unbaked": true}) != "" and Bake.refusal(DIR + "/baked.json", {"--world-seed": "2"}) != "",
		"and nothing is baked from a trial layout")

## What Bake.run() reads from main.gd: the layout on the ground, with every place in it.
class FakeMain extends Node:
	var layout := {}
	var tag_gates: Array = []
	var turf := FakeTurf.new()

class FakeTurf extends RefCounted:
	var zones := Zones.new()

## A whole bake, into files of the test's own: it adds the one place missing, changes no
## byte the second time, and leaves both files alone when it fails.
static func _bake_run(t: SceneTree) -> void:
	var main := FakeMain.new()
	for id in PlaceCatalog.ids():
		main.layout[id] = WorldData.place(id)
	main.tag_gates = WorldData.tag_gates()
	main.turf.zones.load_baked(WorldData.zones_data())
	var full := FileAccess.get_file_as_string(WorldData.places_path)
	var zones := FileAccess.get_file_as_string(WorldData.zones_path)
	var lacking: Dictionary = JSON.parse_string(full)
	lacking.places.erase("garage")
	lacking.places.bodega.xz = [1.0, 2.0]  # not where the layout has it: the file's entry must win
	var keep := [WorldData.places_path, WorldData.zones_path]
	WorldData.places_path = DIR + "/run_places.json"
	WorldData.zones_path = DIR + "/run_zones.json"
	WorldData.forget()
	_write(WorldData.places_path, Bake.to_text(lacking))
	if FileAccess.file_exists(WorldData.zones_path):
		DirAccess.remove_absolute(WorldData.zones_path)

	t._check(Bake.run(main, {}) == 0, "a bake with one place missing succeeds")
	var after: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(WorldData.places_path))
	t._check(after.places.size() == lacking.places.size() + 1 and WorldData.place("garage") == main.layout.garage, "it adds that place, where it stands")
	after.places.erase("garage")
	t._check(after == lacking, "and changes nothing else in the file")
	t._check(FileAccess.get_file_as_string(WorldData.zones_path) == zones, "with no zones file it writes the zones")

	var places_bytes := FileAccess.get_file_as_bytes(WorldData.places_path)
	var zones_bytes := FileAccess.get_file_as_bytes(WorldData.zones_path)
	t._check(Bake.run(main, {}) == 0 and FileAccess.get_file_as_bytes(WorldData.places_path) == places_bytes
		and FileAccess.get_file_as_bytes(WorldData.zones_path) == zones_bytes, "a second bake changes no bytes")

	# A place to add, but the zones file is damaged: neither file is touched.
	_write(WorldData.places_path, Bake.to_text(lacking))
	_write(WorldData.zones_path, "{\"rows\": [")
	t._check(Bake.run(main, {}) == 1, "a bake with a damaged file fails")
	t._check(FileAccess.get_file_as_string(WorldData.places_path) == Bake.to_text(lacking)
		and FileAccess.get_file_as_string(WorldData.zones_path) == "{\"rows\": [", "and leaves both files as they were")
	WorldData.places_path = keep[0]
	WorldData.zones_path = keep[1]
	WorldData.forget()
	main.free()

static func _write(path: String, text: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()
