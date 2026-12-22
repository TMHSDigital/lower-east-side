extends RefCounted
## Checks OpenStreetMap JSON before the game builds from it or caches it.
## Preloaded where used (main.gd), so it works without the editor's class cache.

## Returns "" if text is usable Overpass/OSM JSON, otherwise a short reason.
static func problem(text: String) -> String:
	if text.strip_edges().is_empty():
		return "empty response"
	var json := JSON.new()  # parse() reports failure quietly, unlike JSON.parse_string()
	if json.parse(text) != OK:
		return "not JSON"
	var data = json.data
	if typeof(data) != TYPE_DICTIONARY:
		return "not JSON"
	if not data.has("elements") or typeof(data.elements) != TYPE_ARRAY:
		return "no elements"
	# Overpass reports timeouts and memory limits in "remark" with HTTP 200 and partial data.
	if String(data.get("remark", "")).to_lower().contains("error"):
		return "server error: %s" % String(data.remark).left(120)
	if data.elements.is_empty():
		return "no map features"
	return ""

## The Overpass request for every building, street, shore and park in an area, south-west to
## north-east corner in degrees.
static func query(south: float, west: float, north: float, east: float) -> String:
	var b := "(%f,%f,%f,%f)" % [south, west, north, east]
	return "[out:json][timeout:60];(way[\"building\"]%s;way[\"highway\"]%s;way[\"natural\"~\"^(water|coastline)$\"]%s;way[\"leisure\"=\"park\"]%s;);out geom;" % [b, b, b, b]

## Writes text to path via a temporary file, so neither a crash nor a full disk ever costs
## the file that was there (replace_file).
static func save_atomic(path: String, text: String) -> bool:
	return replace_file(path, text.to_utf8_buffer())

## Puts `bytes` in a new file; tests swap it for one that writes less than it was given.
static var write_fn: Callable = func(file: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(file, FileAccess.WRITE)
	if f != null:
		f.store_buffer(bytes)
		f.close()

## Replaces the file at path with `bytes`: they are written to path.new and read back, and
## only when every byte is there is that file moved into place (put_in_place). False if it
## can't be done. A path.new that isn't complete is removed, and no other file is touched.
static func replace_file(path: String, bytes: PackedByteArray, move := Callable()) -> bool:
	var staged := path + ".new"
	write_fn.call(staged, bytes)
	if not FileAccess.file_exists(staged):
		return false
	if FileAccess.get_file_as_bytes(staged) != bytes:
		DirAccess.remove_absolute(staged)
		return false
	return put_in_place(path, move)

## Moves the complete path.new over the file at path with `move` (from, to: as
## DirAccess.rename_absolute), and removes the older path.tmp. If path can't be replaced
## it returns false and the new file waits as path.tmp, out of the way of the next write:
## it is the newest there is, and on Windows, where a move first removes the old file, it
## can be the only one. If that move fails as well, it stays path.new.
static func put_in_place(path: String, move := Callable()) -> bool:
	if not move.is_valid():
		move = func(from: String, to: String) -> int: return DirAccess.rename_absolute(from, to)
	if move.call(path + ".new", path) != OK:
		move.call(path + ".new", path + ".tmp")
		return false
	if FileAccess.file_exists(path + ".tmp"):
		DirAccess.remove_absolute(path + ".tmp")
	return true
