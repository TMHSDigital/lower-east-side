extends RefCounted
## Reads and writes the saved run (user://save.json). A missing, corrupt or
## out-of-date file reads as {} so the game simply starts a new run.

const MapData := preload("res://scripts/map_data.gd")
const PATH := "user://save.json"
const VERSION := 2
const OLD_RUN_NOTICE := "Your old run was saved by an earlier version and can't carry into this one. A new empire starts here."

static var path := PATH  # tests point this at a scratch file

static func write(data: Dictionary) -> bool:
	var d := data.duplicate()
	d["version"] = VERSION
	return MapData.save_atomic(path, JSON.stringify(d, "\t"))

static func read() -> Dictionary:
	# A crash between deleting the old save and renaming the new one into place
	# leaves only the finished temp file; use it.
	var file := path if FileAccess.file_exists(path) else path + ".tmp"
	if not FileAccess.file_exists(file):
		return {}
	var json := JSON.new()  # parse() fails quietly, unlike JSON.parse_string()
	if json.parse(FileAccess.get_file_as_string(file)) != OK:
		push_warning("Ignoring a corrupt save in %s" % file)
		return {}
	var data = json.data
	if typeof(data) != TYPE_DICTIONARY or data.get("version") != float(VERSION):
		if typeof(data) == TYPE_DICTIONARY and data.get("version") == 1.0:
			_retire_v1(file)
		else:
			push_warning("Ignoring a save in %s that this version can't read" % file)
		return {}
	return data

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

## Whether there is a saved run to continue (one read() would load).
static func exists() -> bool:
	return not read().is_empty()

## How back_up() moves and copies files; tests swap these to make a step fail. Each
## takes (from, to) and returns an Error, as DirAccess.rename_absolute and
## DirAccess.copy_absolute do.
static var rename_fn: Callable = func(from: String, to: String) -> int: return DirAccess.rename_absolute(from, to)
static var copy_fn: Callable = func(from: String, to: String) -> int: return DirAccess.copy_absolute(from, to)

## Starting a new empire over a saved run: keep the old save as save_backup.json beside
## it, then clear the save. The run is copied to a staging file next to the backup and
## checked byte for byte, then moved over the old backup (or copied over it when the move
## fails, as it can on Windows with the file held open) and checked again. Only then is
## the save cleared: if any step fails, the save and the old backup stay as they were and
## this returns false. With no save there is nothing to keep, and it returns true.
static func back_up() -> bool:
	var file := path if FileAccess.file_exists(path) else path + ".tmp"
	if not FileAccess.file_exists(file):
		return true
	var run := FileAccess.get_file_as_bytes(file)
	var backup := backup_path()
	var staged := backup + ".new"
	if FileAccess.file_exists(staged):
		DirAccess.remove_absolute(staged)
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
	erase()
	return true

## Whether the file at p exists and holds exactly these bytes.
static func _holds(p: String, bytes: PackedByteArray) -> bool:
	return FileAccess.file_exists(p) and FileAccess.get_file_as_bytes(p) == bytes

static func _drop(p: String) -> void:
	if FileAccess.file_exists(p):
		DirAccess.remove_absolute(p)

static func erase() -> void:
	for file in [path, path + ".tmp"]:
		if FileAccess.file_exists(file):
			DirAccess.remove_absolute(file)

## Reads a whole number from loaded JSON (numbers come back as floats).
static func num(d: Dictionary, key: String, fallback := 0) -> int:
	var v = d.get(key)
	return int(v) if typeof(v) in [TYPE_INT, TYPE_FLOAT] else fallback
