extends RefCounted
## The baked layout: where every place, tag gate and turf zone is, read from
## data/places.json and data/zones.json. M1 found them from the map at each launch; on a
## bigger map the same draws would land elsewhere, and saves name zones and tag gates, so
## they are written down once (debug/bake.gd, `tools/test.ps1 -BakeWorld`) and read back.
##
## Nothing here is fatal: a missing or damaged file, or an entry that isn't there, is an
## empty answer, and the game draws that part live instead (main.gd, with a warning).
##
## places.json: {"places": {id: {"xz", "to_street", "dir"}}, "tag_gates": [{"stand", "n",
## "w"}]}, map metres, x east and y south, a zero direction left out.
## zones.json: see zones.gd's to_baked().

## Where the files are; tests point these elsewhere, then call forget().
static var places_path := "res://data/places.json"
static var zones_path := "res://data/zones.json"

static var _places = null  # the parsed files, once read
static var _zones = null

## A baked place: `xz` where it is, `to_street` the way a door faces, `dir` the way a
## parked car's street runs (for "start", the way the player looks). A direction it has
## no use for is zero. {} if the place isn't baked, or its entry is damaged.
static func place(id: String) -> Dictionary:
	var all = _places_doc().get("places")
	return read_place(all.get(id)) if all is Dictionary else {}

## The baked tag gates (graffiti.gd): {stand, n, w}. All of them or, if the list is
## missing or any gate is damaged, none.
static func tag_gates() -> Array:
	return read_gates(_places_doc().get("tag_gates"))

## The baked zones, for Zones.load_baked(), which checks them. {} if there are none.
static func zones_data() -> Dictionary:
	if _zones == null:
		_zones = read_file(zones_path)
	return _zones

## Drops what was read, so the next call reads the files again.
static func forget() -> void:
	_places = null
	_zones = null

static func _places_doc() -> Dictionary:
	if _places == null:
		_places = read_file(places_path)
	return _places

## The JSON object in a file, or {} with a warning when it is missing or isn't one.
static func read_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_warning("No baked layout in %s" % path)
		return {}
	var json := JSON.new()  # parse() reports failure quietly, unlike JSON.parse_string()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Dictionary:
		push_warning("Ignoring the damaged baked layout in %s" % path)
		return {}
	return json.data

## One entry of "places" as place() gives it, or {} if it is damaged.
static func read_place(raw) -> Dictionary:
	if not raw is Dictionary:
		return {}
	var out := {"xz": vec(raw.get("xz")), "to_street": vec(raw.get("to_street", [0, 0])), "dir": vec(raw.get("dir", [0, 0]))}
	return {} if out.values().has(null) else out

## The "tag_gates" list as tag_gates() gives it, or [] if any of it is damaged.
static func read_gates(raw) -> Array:
	var out := []
	for g in raw if raw is Array else []:
		if not g is Dictionary or vec(g.get("stand")) == null or vec(g.get("n")) == null or not numbers([g.get("w")], 1):
			return []
		out.append({"stand": vec(g.stand), "n": vec(g.n), "w": float(g.w)})
	return out

## A Vector2 from [x, y], or null if it isn't two plain numbers.
static func vec(v):
	return Vector2(v[0], v[1]) if numbers(v, 2) else null

## True if v is an array of exactly `count` finite numbers.
static func numbers(v, count: int) -> bool:
	return v is Array and v.size() == count and v.all(func(n): return (n is float or n is int) and is_finite(n))
