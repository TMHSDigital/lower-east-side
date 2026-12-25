extends RefCounted
## --bake-world (tools/test.ps1 -BakeWorld): writes the layout this run drew into
## data/places.json and data/zones.json, for world/world_data.gd to read back. The game
## itself places everything (main.gd): what is baked from the files, the rest live. This
## adds the places the file lacks, and zones for the ground inside the outline that has none
## (zones.gd's extend(), cut as catalog/turf_areas.gd says), numbered on from the last. It
## never changes an entry that is there: every zone keeps its id, its blocks and its borders,
## so changing how ground is cut does nothing to ground that is baked. Baking again with
## nothing missing leaves both files alone. The map of the curbs (world/ground.gd) is another
## matter: it holds nothing but what the streets give, so it is drawn anew when they change. For developers: the files are checked in, and a
## unit test fails while a catalog place or a piece of the map isn't in them.

const WorldData := preload("res://scripts/world/world_data.gd")
const Zones := preload("res://scripts/world/zones.gd")
const PlaceCatalog := preload("res://scripts/catalog/places.gd")
const MapData := preload("res://scripts/map_data.gd")
const Outline := preload("res://scripts/world/outline.gd")
const TurfAreas := preload("res://scripts/catalog/turf_areas.gd")

## Bakes the layout of a running game (main.gd, everything placed). Returns the exit code.
static func run(main: Node, switches: Dictionary) -> int:
	for path in [WorldData.places_path, WorldData.zones_path]:
		var why := refusal(path, switches)
		if why != "":
			return _failed(why)
	var unplaced := PlaceCatalog.ids().filter(func(id): return not main.layout.has(id) or main.layout[id].get(_facing(id), Vector2.ZERO) == Vector2.ZERO)
	if not unplaced.is_empty():
		return _failed("no spot was found for %s" % ", ".join(unplaced))
	var old := WorldData.read_file(WorldData.places_path) if FileAccess.file_exists(WorldData.places_path) else {}
	var places := add_places(old, main.layout, main.tag_gates)
	var ok := _write(WorldData.places_path, old, places)
	# With no file, main.gd has cut them all from the map already.
	var old_zones := WorldData.read_file(WorldData.zones_path) if FileAccess.file_exists(WorldData.zones_path) else {}
	var zones: Zones = main.turf.zones
	zones.extend(main._builder.roads, Outline.POLY, TurfAreas.AREAS)
	ok = _write(WorldData.zones_path, old_zones, zones.to_baked()) and ok
	var ground = main._builder.get("ground")
	if ground != null and not ground.baked:  # the streets are others now
		ok = ground.write(main._builder.streets) and ok
		print("BAKE wrote %s" % main._builder.Ground.FILE)
	WorldData.forget()
	return 0 if ok else 1

## Why a file must not be baked into, or "". One that is there but damaged would lose the
## entries that can't be read, and with --unbaked or --world-seed the layout on the ground
## isn't the one the files hold.
static func refusal(path: String, switches: Dictionary) -> String:
	if switches.has("--unbaked") or switches.has("--world-seed"):
		return "--bake-world can't be used with --unbaked or --world-seed"
	if not FileAccess.file_exists(path):
		return ""
	var d := WorldData.read_file(path)
	var ok := false
	if path == WorldData.zones_path:
		ok = not Zones.new().load_baked(d).is_empty()
	else:
		ok = d.get("places") is Dictionary and d.get("tag_gates") is Array \
			and d.places.values().all(func(p): return not WorldData.read_place(p).is_empty()) \
			and WorldData.read_gates(d.tag_gates).size() == d.tag_gates.size()
	return "" if ok else "%s is damaged; restore it from git first" % path

## places.json's contents with the places it lacks added from `layout` (id -> {xz,
## to_street, dir}), and the tag gates if it has none. `old` ({} for a new file) is not
## changed, and neither is any entry in it.
static func add_places(old: Dictionary, layout: Dictionary, gates: Array) -> Dictionary:
	var out := {"places": {}, "tag_gates": []}
	out.merge(old.duplicate(true), true)
	for id in layout:
		if out.places.has(id):
			continue
		var e := {"xz": _pair(layout[id].xz)}
		for key in ["to_street", "dir"]:
			if layout[id][key] != Vector2.ZERO:
				e[key] = _pair(layout[id][key])
		out.places[id] = e
	if out.tag_gates.is_empty():
		out.tag_gates = gates.map(func(g): return {"stand": _pair(g.stand), "n": _pair(g.n), "w": g.w})
	return out

## A baked file's text: each entry of a top-level list or table on its own line, so a
## diff shows which place or zone changed. The same data always gives the same bytes.
static func to_text(d: Dictionary) -> String:
	var parts := PackedStringArray()
	for key in d:
		var v = d[key]
		var lines := PackedStringArray()
		if v is Dictionary:
			for k in v:
				lines.append("\t\t%s: %s" % [JSON.stringify(k), _inline(v[k])])
		elif v is Array and not v.is_empty() and (v[0] is Array or v[0] is Dictionary):
			for e in v:
				lines.append("\t\t" + _inline(e))
		if lines.is_empty():
			parts.append("\t%s: %s" % [JSON.stringify(key), _inline(v)])
		else:
			var ends := "{}" if v is Dictionary else "[]"
			parts.append("\t%s: %s\n%s\n\t%s" % [JSON.stringify(key), ends[0], ",\n".join(lines), ends[1]])
	return "{\n%s\n}\n" % ",\n".join(parts)

static func _inline(v) -> String:
	if v is Dictionary:
		return "{%s}" % ", ".join(PackedStringArray(v.keys().map(func(k): return "%s: %s" % [JSON.stringify(k), _inline(v[k])])))
	if v is Array:
		return "[%s]" % ", ".join(PackedStringArray(v.map(_inline)))
	if v is int or v is float:
		return _number(v)
	return JSON.stringify(v)

## Nine decimals, enough to read a position or direction back as the same number, with
## the zeros at the end left out. Not JSON.stringify, whose digits vary by Godot version,
## nor "%.9f", which rounds a number exactly halfway down on Linux and up on Windows.
static func _number(v: float) -> String:
	var n := roundi(absf(v) * 1e9)
	var s := ("%d.%09d" % [n / 1000000000, n % 1000000000]).rstrip("0").rstrip(".")
	return "-" + s if v < 0.0 and n > 0 else s

static func _pair(p: Vector2) -> Array:
	return [p.x, p.y]

static func _facing(id: String) -> String:
	return "dir" if PlaceCatalog.has_dir(id) else "to_street"

static func _write(path: String, old: Dictionary, new: Dictionary) -> bool:
	var text := to_text(new)
	if not old.is_empty() and text == to_text(old):
		print("BAKE %s unchanged" % path)
		return true
	if not MapData.save_atomic(ProjectSettings.globalize_path(path), text):
		_failed("could not write %s" % path)
		return false
	print("BAKE wrote %s" % path)
	return true

static func _failed(why: String) -> int:
	print("BAKE FAILED: " + why)
	push_error("Bake failed: " + why)
	return 1
