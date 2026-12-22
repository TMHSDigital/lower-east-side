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

## Replaces the file at path with `bytes`: they are written to path.tmp and read back, and
## only when every byte is there is that file moved over the old one with `move` (from, to:
## as DirAccess.rename_absolute). False if it can't be done. A temp file that isn't
## complete is removed and the old file is untouched. A complete one that couldn't be
## moved stays: it is the newest there is, and on Windows, where a move first removes the
## old file, it can be the only one.
static func replace_file(path: String, bytes: PackedByteArray, move := Callable()) -> bool:
	var tmp := path + ".tmp"
	write_fn.call(tmp, bytes)
	if not FileAccess.file_exists(tmp):
		return false
	if FileAccess.get_file_as_bytes(tmp) != bytes:
		DirAccess.remove_absolute(tmp)
		return false
	if not move.is_valid():
		move = func(from: String, to: String) -> int: return DirAccess.rename_absolute(from, to)
	return move.call(tmp, path) == OK
