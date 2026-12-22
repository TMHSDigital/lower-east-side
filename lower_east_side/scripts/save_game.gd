extends RefCounted
## Reads and writes the saved run (user://save.json). With no save the game starts a new
## run. An M1 save (version 2) is converted when it is read (save_migrate.gd), and the old
## file is kept as save_v2_backup.json first. A save that can't be read is left as it is
## and reported (status()); nothing is written over it until the player starts a new
## empire, which keeps it as a backup.

const MapData := preload("res://scripts/map_data.gd")
const SaveMigrate := preload("res://scripts/save_migrate.gd")
const WorldData := preload("res://scripts/world/world_data.gd")
const Zones := preload("res://scripts/world/zones.gd")
const PATH := "user://save.json"
const VERSION := 3
const OLD_RUN_NOTICE := "Your old run was saved by an earlier version and can't carry into this one. A new empire starts here."
const GROWN_NOTICE := "The neighbourhood got bigger while you were out. Your businesses pay less now, and they have bills."

static var path := PATH  # tests point this at a scratch file
## The save read() could not open or convert, so write() leaves it alone; "" for none.
static var _refused := ""

## Saves the run. False if it couldn't, or if the save there is one read() had to refuse.
static func write(data: Dictionary) -> bool:
	if _is_refused():
		return false
	# The last save can be in the temp file alone, when its move into place failed after
	# the old file was gone. Writing would start by emptying that file.
	var tmp := path + ".tmp"
	if not FileAccess.file_exists(path) and _look(tmp).kind in [&"v2", &"v3"] and rename_fn.call(tmp, path) != OK:
		return false
	var d := data.duplicate()
	d["version"] = VERSION
	return MapData.save_atomic(path, JSON.stringify(d, "\t"))

## What is saved: &"none" (nothing to continue: no file, or a version 1 save, which
## read() sets aside), &"ok", or &"unreadable" (damaged, from a newer version, or an M1
## save that couldn't be converted). Only looks: it never converts or writes anything.
static func status() -> StringName:
	var found := _find()
	if found.kind in [&"none", &"v1"]:
		return &"none"
	if _is_refused() or found.kind == &"unreadable":
		return &"unreadable"
	return &"ok"

## Whether there is a saved run to continue. Only looks, as status() does.
static func exists() -> bool:
	return status() == &"ok"

## The saved run, or {} when there is none or it can't be read (status() says which). An
## M1 save is converted here, once: the file is version 3 afterwards.
static func read() -> Dictionary:
	_refused = ""
	var found := _find()
	match found.kind:
		&"none":
			return {}
		&"v1":
			_retire_v1(found.file)
			return {}
		&"unreadable":
			return _refuse("Can't read the save %s; leaving it as it is" % found.file)
		&"v2":
			return _convert(found)
	if not _keep_leftover(found):
		return _refuse("Can't keep a copy of the save left in %s.tmp" % path)
	if found.file != path and not _move_into_place(found.file):
		if FileAccess.file_exists(path):
			return _refuse("Can't move the newer save %s into place" % found.file)
	_queue_notice(found.data)
	return found.data

## The file holding the run and what is in it: {file, kind, data}, with the kind
## &"none", &"v1", &"v2", &"v3" or &"unreadable". For &"v2", `data` is the save already
## converted (in memory), and one that can't be is &"unreadable".
## A save cut off halfway, or one that couldn't replace save.json, leaves a temp file. The
## next save writes over it, so the game never leaves one older than save.json: when
## save.json is missing or damaged and the temp file is complete, that is the run. With
## both complete, the temp file is taken only if it says itself that it is the same run
## played further (_is_further); files can be moved about by hand.
static func _find() -> Dictionary:
	var tmp := path + ".tmp"
	if not FileAccess.file_exists(path):
		return _look(tmp)
	var main := _look(path)
	if main.kind in [&"v2", &"v3"] or main.get("damaged", false):
		var spare := _look(tmp)
		if spare.kind in [&"v2", &"v3"] and (main.kind == &"unreadable" or _is_further(spare.data, main.data)):
			return spare
	return main

## Whether save a is the run in save b, later on: the same seed, and more time played.
static func _is_further(a: Dictionary, b: Dictionary) -> bool:
	for key in ["seed", "elapsed"]:
		for d in [a, b]:
			if not typeof(d.get(key)) in [TYPE_INT, TYPE_FLOAT]:
				return false
	return int(a.seed) == int(b.seed) and int(a.seed) != 0 and a.elapsed > b.elapsed

static func _look(file: String) -> Dictionary:
	var out := {"file": file, "kind": &"none", "data": {}}
	if not FileAccess.file_exists(file):
		return out
	out.kind = &"unreadable"
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return out  # held by another program, say: that doesn't make it damaged
	var text := f.get_buffer(f.get_length()).get_string_from_utf8()
	f.close()
	var json := JSON.new()  # parse() fails quietly, unlike JSON.parse_string()
	if json.parse(text) != OK or not json.data is Dictionary \
			or not typeof(json.data.get("version")) in [TYPE_INT, TYPE_FLOAT]:
		out["damaged"] = true
		return out
	match int(json.data.version) if json.data.version == floorf(json.data.version) else 0:
		1:
			out.kind = &"v1"
		2:
			out.data = SaveMigrate.v2_to_v3(json.data, _zone_ids())
			if not out.data.is_empty():
				out.kind = &"v2"
		VERSION:
			out.kind = &"v3"
			out.data = json.data
	return out

## The ids of the map's turf zones, or [] if the baked ones can't be read.
static func _zone_ids() -> Array:
	return Zones.new().load_baked(WorldData.zones_data()).map(func(z): return z.id)

## Opens an M1 save as version 3. The old file is kept and checked first; until the new
## one is complete beside it and moved into place, save.json (or the temp file M1 left)
## is the old file, so a game closed at any point here opens the run again next time.
static func _convert(found: Dictionary) -> Dictionary:
	if not _keep_leftover(found):
		return _refuse("Can't keep a copy of the save left in %s.tmp, so nothing is converted" % path)
	if not _keep_new(found.file, v2_backup_path(), true):
		return _refuse("Couldn't keep a copy of the save %s, so it isn't converted" % found.file)
	if found.file != path and not _move_into_place(found.file):
		return _refuse("Couldn't move the save %s into place, so it isn't converted" % found.file)
	if not MapData.replace_file(path, JSON.stringify(found.data, "\t").to_utf8_buffer(), rename_fn) and FileAccess.file_exists(path):
		_drop(path + ".tmp")
		return _refuse("Couldn't put the converted save in place of %s" % path)
	_queue_notice(found.data)
	return found.data

## Moves a finished temp file to save.json, after keeping the save.json it replaces as
## save_damaged.json or, if it was a good one, save_older.json. False, with both files as
## they were, if either can't be done.
static func _move_into_place(tmp: String) -> bool:
	if FileAccess.file_exists(path):
		var aside := "save_damaged.json" if _look(path).kind == &"unreadable" else "save_older.json"
		if not _keep_new(path, path.get_base_dir().path_join(aside)):
			return false
	return rename_fn.call(tmp, path) == OK

## A complete save in the temp file that isn't the run being opened would be lost to the
## next save: keep it as save_leftover.json. True if it is kept, or there is none, or it is
## only the same save again (a conversion cut off just before the end).
static func _keep_leftover(found: Dictionary) -> bool:
	var tmp := path + ".tmp"
	if found.file == tmp:
		return true
	var spare := _look(tmp)
	if not spare.kind in [&"v2", &"v3"] or _as_saved(spare.data) == _as_saved(found.data):
		return true
	return _keep_new(tmp, path.get_base_dir().path_join("save_leftover.json"))

## The data as it comes back from a file, where every number is a float.
static func _as_saved(d: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(d))

## Remembers that the save can't be used, so nothing is written over it. Returns {}.
static func _refuse(why: String) -> Dictionary:
	push_warning(why)
	_refused = path
	return {}

static func _is_refused() -> bool:
	return _refused == path and (FileAccess.file_exists(path) or FileAccess.file_exists(path + ".tmp"))

## Whether the player still has to be told that this converted M1 run has changed.
static func has_notice(d: Dictionary) -> bool:
	return d.get("notice") is String and d.notice == "grown"

## Holds that notice in GameState until the HUD exists (main.gd shows it).
static func _queue_notice(d: Dictionary) -> void:
	# Not the GameState identifier: scripts run by the test harness don't see autoloads by name.
	var state = Engine.get_main_loop().root.get_node_or_null("GameState")
	if state != null and has_notice(d):
		state.queued_toast = GROWN_NOTICE

## Version 1 saves are not migrated. Keep the file as save_v1_backup.json beside the
## save (once, so the notice shows once) and tell the player; GameState holds the
## notice until the HUD exists.
static func _retire_v1(file: String) -> void:
	var backup := path.get_base_dir().path_join("save_v1_backup.json")
	if FileAccess.file_exists(backup):
		DirAccess.remove_absolute(backup)
	if DirAccess.rename_absolute(file, backup) != OK:
		push_warning("Could not keep the old save %s as a backup" % file)
		erase()  # still start fresh, and don't repeat the notice
	for stale in [path, path + ".tmp"]:
		if FileAccess.file_exists(stale):
			DirAccess.remove_absolute(stale)
	# Not the GameState identifier: scripts run by the test harness don't see autoloads by name.
	var state = Engine.get_main_loop().root.get_node_or_null("GameState")
	if state != null:
		state.queued_toast = OLD_RUN_NOTICE
		state.toast.emit(OLD_RUN_NOTICE)

## The file a New Empire over an existing run keeps that run in, beside the save.
static func backup_path() -> String:
	return path.get_base_dir().path_join("save_backup.json")

## The file a converted M1 save is kept in, beside the save. Another M1 save converted
## later goes in save_v2_backup_2.json, and so on (_keep_new).
static func v2_backup_path() -> String:
	return path.get_base_dir().path_join("save_v2_backup.json")

## How backups and conversions move and copy files; tests swap these to make a step fail. Each
## takes (from, to) and returns an Error, as DirAccess.rename_absolute and
## DirAccess.copy_absolute do.
static var rename_fn: Callable = func(from: String, to: String) -> int: return DirAccess.rename_absolute(from, to)
static var copy_fn: Callable = func(from: String, to: String) -> int: return DirAccess.copy_absolute(from, to)

## Starting a new empire over a saved run (or over a save that can't be read): keep the
## file as save_backup.json beside it, then clear the save. If it can't be kept, the save
## and the old backup stay as they were and this returns false. With no save there is
## nothing to keep, and it returns true.
static func back_up() -> bool:
	var file: String = _find().file
	if not FileAccess.file_exists(file):
		return true
	if not _keep(file, backup_path()):
		return false
	erase()
	return true

## Copies a file to `backup`, or if that name is taken by another one, to the first free
## of backup_2, backup_3...: what was kept before is never replaced, and the same bytes
## aren't kept twice. `over_damaged` lets it replace a backup that is no whole save (one
## cut off halfway).
static func _keep_new(file: String, backup: String, over_damaged := false) -> bool:
	var run := FileAccess.get_file_as_bytes(file)
	var to := backup
	var n := 1
	while FileAccess.file_exists(to) and not _holds(to, run) and not (over_damaged and _look(to).get("damaged", false)):
		n += 1
		to = "%s_%d.%s" % [backup.get_basename(), n, backup.get_extension()]
	return _keep(file, to)

## Copies a save to a backup file. The copy is staged next to the backup and checked byte
## for byte, then moved over the old backup (or copied over it when the move fails, as it
## can on Windows with the file held open) and checked again. False if any step fails;
## `file` itself is never touched.
static func _keep(file: String, backup: String) -> bool:
	var run := FileAccess.get_file_as_bytes(file)
	var staged := backup + ".new"
	_drop(staged)
	if _holds(backup, run):
		return true
	if copy_fn.call(file, staged) != OK or not _holds(staged, run):
		push_warning("Could not stage a backup of the save %s" % file)
		_drop(staged)
		return false
	if rename_fn.call(staged, backup) != OK:
		# The move can fail (a file held open, an old backup in the way): copy instead.
		if copy_fn.call(staged, backup) != OK:
			push_warning("Could not keep the old save %s as %s" % [file, backup])
	_drop(staged)
	if not _holds(backup, run):
		push_warning("The backup %s doesn't hold the save; the save is kept" % backup)
		return false
	return true

## Whether the file at p exists and holds exactly these bytes.
static func _holds(p: String, bytes: PackedByteArray) -> bool:
	return FileAccess.file_exists(p) and FileAccess.get_file_as_bytes(p) == bytes

static func _drop(p: String) -> void:
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)

static func erase() -> void:
	_refused = ""
	for file in [path, path + ".tmp"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)

## Reads a whole number from loaded JSON (numbers come back as floats).
static func num(d: Dictionary, key: String, fallback := 0) -> int:
	var v = d.get(key)
	return int(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else fallback
